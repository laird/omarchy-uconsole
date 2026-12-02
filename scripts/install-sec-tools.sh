#!/usr/bin/env bash
# A lean, standard security toolkit. Everything here is in the official Arch
# repositories; this is not the full Kali metapackage.
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
pkg_file="$script_dir/security-packages.txt"
LOG=/tmp/sectools.log
: > "$LOG"
while pgrep -x pacman >/dev/null; do sleep 15; done

mapfile -t PKGS < <(grep -vE '^\s*(#|$)' "$pkg_file")

status=0
sudo pacman -S --needed --noconfirm "${PKGS[@]}" >>"$LOG" 2>&1 || status=$?
if [[ $status -eq 0 && -x /usr/bin/vendor_perl/exiftool ]]; then
    sudo ln -sf /usr/bin/vendor_perl/exiftool /usr/local/bin/exiftool
fi
echo "EXIT=$status" >> "$LOG"
exit "$status"
