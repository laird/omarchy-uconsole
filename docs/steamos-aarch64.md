# SteamOS aarch64 package repositories

The setup enables Valve’s Holo Core aarch64 preview in the system pacman
configuration as `steam-core` and `steam-extra`. The repositories
use Valve’s [`mash-20251118.3` snapshot](https://holo-packages.steamos.cloud/holo-core-aarch64-preview/mash-20251118.3/).

Upstream Arch Linux targets x86-64. The community-maintained uConsole image
uses the separate Arch Linux ARM port. Valve’s preview repositories supply
additional packages for this setup. [Arch Linux](https://archlinux.org/about/),
[Arch Linux ARM](https://archlinuxarm.org/about)

On an existing Arch Linux ARM installation, run the setup from this checkout.

```bash
sudo ./scripts/install-steamos-repos.sh
sudo pacman -Syu
```

Use `pacman -Sl steam-core` or `pacman -Sl steam-extra` to list the packages.
Select a SteamOS package by qualifying its name, for example
`sudo pacman -S steam-extra/gamescope`. Valve’s builds may require a runtime
different from the one on Arch Linux ARM, so check the proposed transaction
before installing.

Valve publishes the databases under `core` and `extra`. The setup fetches them
under the `steam-` aliases locally, and pacman downloads packages from Valve
directly. A daily systemd timer refreshes the mirrored databases. To refresh
immediately, run `sudo systemctl start steamos-repos.service` and then
`sudo pacman -Syu`.

Regular installs, dependency resolution, and system upgrades use the existing
Arch Linux ARM and uConsole sources. Hyprland continues to use the
[aarch64 Arch Linux ARM package](https://archlinuxarm.org/packages/aarch64/hyprland)
or the existing Omarchy repository, depending on your system configuration.

Valve’s preview includes unsigned packages. Signatures are optional for these
two repositories, and pacman checks package hashes against the databases fetched
from Valve over HTTPS. The Steam client and Steam Frame interface are
distributed separately.
