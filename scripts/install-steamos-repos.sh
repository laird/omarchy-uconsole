#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID != 0 || $(uname -m) != aarch64 ]]; then
    echo 'Run this script as root on an aarch64 Arch Linux ARM system.' >&2
    exit 1
fi

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
config=/etc/pacman.conf
include='Include = /etc/pacman.d/steamos-aarch64.conf'
if ! grep -Fxq "$include" "$config"; then
    repositories=$(pacman-conf --config "$config" --repo-list)
    if grep -Exq 'steam-(core|extra)' <<<"$repositories"; then
        echo 'Remove the existing steam-core or steam-extra section before installing this include.' >&2
        exit 1
    fi
fi

"$repo/scripts/refresh-steamos-repos.sh"
install -Dm755 "$repo/scripts/refresh-steamos-repos.sh" /usr/local/libexec/refresh-steamos-repos
install -Dm644 "$repo/config/steamos-aarch64-pacman.conf" /etc/pacman.d/steamos-aarch64.conf
install -Dm644 "$repo/config/steamos/steamos-repos.service" /etc/systemd/system/steamos-repos.service
install -Dm644 "$repo/config/steamos/steamos-repos.timer" /etc/systemd/system/steamos-repos.timer

if ! grep -Fxq "$include" "$config"; then
    printf '\n%s\n' "$include" >> "$config"
fi
systemctl --root=/ enable steamos-repos.timer
if [[ -d /run/systemd/system ]]; then
    systemctl start steamos-repos.timer
fi
