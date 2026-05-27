cat > ~/fix-t2-boot.sh <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

echo "== T2 boot config fixer =="

if [[ $EUID -ne 0 ]]; then
  echo "Run met sudo:"
  echo "sudo bash ~/fix-t2-boot.sh"
  exit 1
fi

BOOT_DIR="/boot"
ENTRY_DIR="$BOOT_DIR/loader/entries"
T2_ENTRY="$ENTRY_DIR/arch-t2.conf"
LOADER_CONF="$BOOT_DIR/loader/loader.conf"

echo "[1/7] Check systemd-boot structuur..."
if [[ ! -d "$ENTRY_DIR" ]]; then
  echo "ERROR: $ENTRY_DIR bestaat niet."
  echo "Je gebruikt mogelijk geen systemd-boot of /boot is niet gemount."
  exit 1
fi

echo "[2/7] Check T2 kernel bestanden..."
if [[ ! -f "$BOOT_DIR/vmlinuz-linux-t2" ]]; then
  echo "ERROR: $BOOT_DIR/vmlinuz-linux-t2 niet gevonden."
  echo "Installeer eerst: sudo pacman -S linux-t2"
  exit 1
fi

echo "[3/7] Root UUID bepalen..."
ROOT_SOURCE="$(findmnt -no SOURCE /)"
ROOT_UUID="$(findmnt -no UUID / || true)"

if [[ -z "${ROOT_UUID}" ]]; then
  echo "ERROR: kon root UUID niet bepalen voor $ROOT_SOURCE"
  echo "Output van findmnt:"
  findmnt /
  exit 1
fi

echo "Root device: $ROOT_SOURCE"
echo "Root UUID:   $ROOT_UUID"

echo "[4/7] apple-bce toevoegen aan mkinitcpio MODULES..."
cp /etc/mkinitcpio.conf /etc/mkinitcpio.conf.bak.$(date +%Y%m%d-%H%M%S)

python - <<'PY'
from pathlib import Path
p = Path("/etc/mkinitcpio.conf")
text = p.read_text()

lines = text.splitlines()
out = []
done = False

for line in lines:
    stripped = line.strip()
    if stripped.startswith("MODULES="):
        prefix = line[:len(line) - len(line.lstrip())]
        start = line.find("(")
        end = line.rfind(")")
        if start != -1 and end != -1 and end > start:
            mods = line[start+1:end].split()
            if "apple-bce" not in mods:
                mods.append("apple-bce")
            newline = prefix + "MODULES=(" + " ".join(mods) + ")"
            out.append(newline)
            done = True
        else:
            out.append(line)
    else:
        out.append(line)

if not done:
    out.append("MODULES=(apple-bce)")

p.write_text("\n".join(out) + "\n")
PY

grep '^MODULES=' /etc/mkinitcpio.conf

echo "[5/7] T2 initramfs bouwen..."
if [[ -f /etc/mkinitcpio.d/linux-t2.preset ]]; then
  mkinitcpio -p linux-t2
else
  echo "WARNING: /etc/mkinitcpio.d/linux-t2.preset niet gevonden."
  echo "Probeer volledige build:"
  mkinitcpio -P
fi

echo "[6/7] systemd-boot entry maken..."
mkdir -p "$ENTRY_DIR"

INITRD_LINES=""
if [[ -f "$BOOT_DIR/intel-ucode.img" ]]; then
  INITRD_LINES+="initrd  /intel-ucode.img"$'\n'
fi
INITRD_LINES+="initrd  /initramfs-linux-t2.img"

cat > "$T2_ENTRY" <<CFG
title   Arch Linux T2
linux   /vmlinuz-linux-t2
${INITRD_LINES}
options root=UUID=${ROOT_UUID} rw
CFG

echo "Gemaakte entry:"
cat "$T2_ENTRY"

echo "[7/7] T2 entry als default zetten..."
if command -v bootctl >/dev/null 2>&1; then
  bootctl set-default arch-t2.conf || true
fi

if [[ -f "$LOADER_CONF" ]]; then
  cp "$LOADER_CONF" "$LOADER_CONF.bak.$(date +%Y%m%d-%H%M%S)"
  if grep -q '^default ' "$LOADER_CONF"; then
    sed -i 's/^default .*/default arch-t2.conf/' "$LOADER_CONF"
  else
    sed -i '1idefault arch-t2.conf' "$LOADER_CONF"
  fi
fi

echo
echo "Klaar. Check:"
echo "ls /boot/loader/entries"
echo "cat /boot/loader/entries/arch-t2.conf"
echo
echo "Reboot daarna met:"
echo "sudo reboot"
EOF

chmod +x ~/fix-t2-boot.sh
sudo bash ~/fix-t2-boot.sh
