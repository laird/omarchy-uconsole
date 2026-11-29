#!/usr/bin/env bash
set -euo pipefail

mirror=/var/lib/steamos-repos
upstream=https://holo-packages.steamos.cloud/holo-core-aarch64-preview/mash-20251118.3

install -d -m 0755 "$mirror" "$mirror/core" "$mirror/extra"
exec 9>"$mirror/.lock"
flock 9
stage=$(mktemp -d "$mirror/.refresh.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT

for repo in core extra; do
    for suffix in db files; do
        archive="$stage/steam-$repo.$suffix"
        curl --fail --silent --show-error --location --retry 2 --max-time 120 \
            "$upstream/$repo/os/aarch64/$repo.$suffix" --output "$archive"
        tar -tf "$archive" >/dev/null
        chmod 0644 "$archive"
    done
done
for repo in core extra; do
    mv -f "$stage/steam-$repo.db" "$stage/steam-$repo.files" "$mirror/$repo/"
done
