# AIO V2 and ARM SDR fixes

## 1. Clock: two problems that keep it wrong

Setting the RTC once ([aio-v2.md](aio-v2.md#set-the-clock)) is necessary but not
sufficient. Two separate faults kept the clock wrong. A wrong clock is what makes
`pacman -Syu` fail with signature and TLS errors on first boot.

### The RTC can lose the race at boot

The `pcf85063` driver can probe before the chip answers:

```
rtc-pcf85063 1-0051: error -EREMOTEIO: RTC chip is not present
rtc-pcf85063 1-0051: probe with driver rtc-pcf85063 failed with error -121
```

When that happens there is no `/dev/rtc0`, and `hwclock` reports *cannot access the
hardware clock*. A few seconds later `i2cdetect -y 1` shows the chip answering
at `0x51`, and binding by hand works:

```bash
echo 1-0051 | sudo tee /sys/bus/i2c/drivers/rtc-pcf85063/bind
```

On a chip that has never been set, the first successful bind logs `POR issue
detected, sending a SW reset`. That is expected. A small oneshot service retries
the bind when `/dev/rtc0` is missing, then sets the system clock from the RTC
before `time-set.target`. It is an early-boot unit, so it needs
`DefaultDependencies=no`. Without that, it creates an ordering cycle, and systemd
quietly drops `systemd-timesyncd` from the boot to break it. If you see
`Job systemd-timesyncd.service/start deleted to break ordering cycle`, this is
the cause.


```bash
sudo install -m755 config/aio-v2/aio-rtc-fix /usr/local/bin/
sudo install -m644 config/aio-v2/aio-rtc-fix.service /etc/systemd/system/
sudo systemctl enable aio-rtc-fix
```

### systemd-networkd stops NTP from ever running

The base image enables **both** `systemd-networkd` (for Ethernet) and
NetworkManager (Wi-Fi). `systemd-timesyncd` asks networkd whether the machine is
online. networkd does not manage `wlan0`, so it answers `ONLINE_STATE=offline`
and timesyncd never sends a packet (`timedatectl timesync-status` shows
`Packet count: 0`). NetworkManager can handle everything, so turn networkd off,
including its socket units, and reboot:

```bash
sudo systemctl disable --now systemd-networkd.service systemd-networkd.socket \
  systemd-networkd-varlink.socket systemd-networkd-varlink-metrics.socket \
  systemd-networkd-resolve-hook.socket systemd-networkd-wait-online.service
sudo reboot
```

### Offline time sync with gpsd and chrony (optional)

When operating without network NTP, [`config/aio-v2/gpsd`](../config/aio-v2/gpsd)
and [`config/aio-v2/chrony.conf`](../config/aio-v2/chrony.conf) configure `gpsd`
to poll `/dev/ttyS0` immediately (`-n`) and `chronyd` to lock system time and
`/dev/rtc0` from GPSD shared memory (`SHM 0`) with online NTP pools preferred when
reachable.

---

## 2. GPIO without root

Without root, `aiov2_ctl` reports every rail as `OFF`, even when one is on. That
makes the boot-rails service look broken when it is not. Create a `gpio` group
and give it the devices:

```bash
sudo groupadd -r gpio
sudo usermod -aG gpio $USER
sudo install -m644 config/aio-v2/60-gpio.rules /etc/udev/rules.d/
sudo udevadm control --reload && sudo udevadm trigger
```

After logging in again, `aiov2_ctl` shows the real state and
`aiov2_ctl SDR on` works without sudo. The launch helpers below also depend on this.

---

## 3. Broken aarch64 packages, and how to find them

An app that installs is not necessarily an app that runs. On the CM4, these
needed fixing.

### LimeSuite crashes every SoapySDR app (SIGILL)

The Arch Linux ARM `limesuite` package (23.11.0-9) contains `ldapr`, an
**ARMv8.3** instruction. The CM4's Cortex-A72 is ARMv8.0 (`/proc/cpuinfo`
features: `fp asimd evtstrm crc32 cpuid`). SoapySDR loads every installed module
when it looks for devices, LimeSuite's included. So Gqrx, SigDigger, GNU Radio,
dump1090_rs and SDR++ all die with an illegal instruction the moment they open a
device, even with no LimeSDR attached:

```
Signal: 4 (ILL)
#0 libLimeSuite.so.23.11-1 + 0x8bd14      ldapr x0, [x19]
```

To scan for this class of problem:

```bash
for f in $(pacman -Qlq limesuite soapysdr gqrx sdrpp-git | grep -E '(/bin/|\.so)'); do
  [ -f "$f" ] && file -b "$f" | grep -q ELF &&
  n=$(objdump -d "$f" | grep -cwE 'ldapr|ldaprb|ldaprh|ldapur') && [ "$n" -gt 0 ] && echo "$f $n"
done
```

Look only for `ldapr*`. The LSE atomics (`cas`, `ldadd`, `swp`...) also appear
throughout normal GCC output, but only inside `-moutline-atomics` helpers that
check the CPU at runtime, so they are harmless. In the whole SDR stack, only
LimeSuite was affected.

The fix is to rebuild LimeSuite on the device with the normal `-march=armv8-a`.
[`scripts/sdr/pkgs/limesuite`](../scripts/sdr/pkgs/limesuite/PKGBUILD) is Arch's
recipe with the GUI, the Octave plugin, the docs and LimeQuickTest turned off,
which keeps the build short:

```bash
cd scripts/sdr/pkgs/limesuite && makepkg -si
LimeUtil --find        # must not crash
```

### SoapySDR cannot see the RTL-SDR

The ALARM `soapyrtlsdr` module was linked against `librtlsdr.so.2`. The current
`rtl-sdr` (2.0.3) ships with SONAME `librtlsdr.so.0`, so the module fails to load
and every SoapySDR client reports *no match*. Rebuild it
([`scripts/sdr/pkgs/soapyrtlsdr`](../scripts/sdr/pkgs/soapyrtlsdr/PKGBUILD); it
needs `-DCMAKE_POLICY_VERSION_MINIMUM=3.5`):

```bash
cd scripts/sdr/pkgs/soapyrtlsdr && makepkg -si
SoapySDRUtil --find=driver=rtlsdr     # with the SDR rail on
```

### Viking hangs before its window appears

Viking 1.11 loads a pixbuf inside a GObject `class_init`. With gdk-pixbuf 2.44,
every decode goes through glycin, and glycin's worker threads need GLib's
type-init lock, which the main thread is holding. The result is a deadlock
(`gly_loader_load` ← `gdk_pixbuf_new_from_resource` ← `g_type_class_get`). This
is not glycin's bwrap sandbox, which works fine here, and
`GLYCIN_DISABLE_SANDBOX` does not help.

[`scripts/sdr/glycin-warmup.c`](../scripts/sdr/glycin-warmup.c) is a small
`LD_PRELOAD` shim. It wraps `gtk_init*()` and decodes one 1×1 PNG straight after
it, so glycin finishes its own setup before the app's `class_init` runs. It cannot
do this from a constructor, because the dynamic loader's lock is held there.

```bash
gcc -O2 -shared -fPIC -o libglycin-warmup.so scripts/sdr/glycin-warmup.c \
  $(pkg-config --cflags --libs gtk+-3.0) -ldl
sudo install -m755 libglycin-warmup.so /usr/local/lib/
printf '#!/bin/sh\nexec env LD_PRELOAD=/usr/local/lib/libglycin-warmup.so /usr/bin/viking "$@"\n' \
  | sudo install -m755 /dev/stdin /usr/local/bin/viking
```

### No sound from the speaker

The uConsole's speaker amplifier is enabled by **GPIO11**, and the base image
ships with that line commented out in `/boot/config.txt`. Audio plays happily into
PipeWire (bcm2835 analog, routed to GPIO 12/13 by `audremap`), but nothing comes
out. GPIO10 is the headphone-detect input.

```bash
sudo pinctrl set 11 op dh                                     # now
sudo sed -i 's/^# gpio=11=op,dh$/gpio=11=op,dh/' /boot/config.txt   # every boot
```

The ALSA `PCM` control on card 0 also defaults to about −20 dB under PipeWire's
own volume. Set it to 0 dB and save it with `amixer -c 0 sset PCM 0dB` and
`sudo alsactl store`.

### SDR++ hangs on its splash screen ("Application Not Responding")

SDR++'s default audio sink (`audio_sink`, RtAudio over ALSA) deadlocks at start-up
on PipeWire's ALSA plugin. It calls `AudioSink::doStop()` → `snd_pcm_drain` on a
stream that never started, and never returns. Switch the radio stream to the
PortAudio sink ("New Audio") and disable the RtAudio one. While you are in
`~/.config/sdrpp/`, also make it CM4-sized:

| File | Setting |
|---|---|
| `config.json` | `moduleInstances."Audio Sink".enabled = false`; add `"New Audio Sink": {"enabled": true, "module": "new_portaudio_sink"}`; `streams.Radio.sink = "New Audio"` |
| `config.json` | `fftSize` 65536 → 8192; `source = "RTL-SDR"`; disable source modules for hardware you do not have (about 20 of them), which cuts start-up time |
| `rtl_sdr_config.json` | `sampleRate` 1024000, fixed `gain` |
| `radio_config.json` | `selectedDemodId` 1 (WFM), `WFM.deempMode` `75us` in the Americas (the default `50us` is Europe) |

Two copies of SDR++ wait on each other's config lock (`ConfigManager locked,
waiting...`) and fight over the radio. To avoid duplicate launches, use
[`sdr-launch`](../scripts/sdr/sdr-launch), which checks for a running copy and focuses it when its window is available. Launch with `--autostart` to start receiving
without pressing play.

### Smaller ones

| Symptom | Fix |
|---|---|
| PyGPSClient: `ImportError: libtk8.6.so` | `sudo pacman -S tk` |
| `modeslive` gone (pyModeS 3 removed it) | `pipx install "pyModeS<3"` |
| direwolf exits: *could not open direwolf.conf* | a receive-only config with `ADEVICE stdin null` |
| `hamlibtcl` links a missing `libtcl8.6.so` | harmless unless you use Hamlib from Tcl |

---

## 4. SDR apps that do build on aarch64

| App | Source | Notes |
|---|---|---|
| gqrx, GNU Radio + gnuradio-osmosdr, URH, inspectrum, SigDigger, rtl_433, multimon-ng, hamlib, kismet, wireshark-qt, viking, gpsd | ALARM repos | `pacman -S` (then section 3) |
| `dump1090_rs` | ALARM repos | ADS-B decoder/server, no display; `sdr-tool adsb` adds one |
| gpredict | AUR `gpredict` | Builds as-is. Drop the `hamradio-menus` dependency |
| direwolf | AUR `direwolf` | Builds as-is |
| CHIRP | AUR `chirp-next` | `arch=any`. Build AUR `python-yattag` first |
| **SDR++** | [`scripts/sdr/pkgs/sdrpp-git`](../scripts/sdr/pkgs/sdrpp-git/PKGBUILD) | See below |
| meshtasticd | [`scripts/sdr/pkgs/meshtasticd-bin`](../scripts/sdr/pkgs/meshtasticd-bin/PKGBUILD) | Use the matching yaml-cpp compatibility package in this tree |
| SDRangel | none | ALARM build needs `log4cpp` and `qt5-websockets`, which are not packaged. Gqrx and SDR++ cover the role |

### SDR++

The AUR `sdrpp-git` recipe only *declares* `x86_64`. The PKGBUILD here sets
`arch=(aarch64)`, pins a known-good commit, and disables modules whose
libraries have no ARM package (`AIRSPYHF`, `SDRPLAY`, `DISCORD_PRESENCE`).
Do **not** enable `OPT_BUILD_WEATHER_SAT_DECODER`: it fails with
`dsp/pll.h: No such file or directory`.

```bash
cd scripts/sdr/pkgs/sdrpp-git && MAKEFLAGS=-j3 makepkg -si
```

Use `-j3` on a 4 GB CM4 so the desktop stays usable. The build takes about half
an hour.

### CHIRP

```bash
for p in python-yattag chirp-next; do
  curl -fsSL https://aur.archlinux.org/cgit/aur.git/snapshot/$p.tar.gz | tar xz
  (cd $p && makepkg -si)
done
```

---

## Bluetooth address and headset audio

The CM4 can start with a placeholder Bluetooth address and fail to route
headset audio. The service below sets an address only when the controller has
no usable one and applies the SCO audio setting. Unblock Bluetooth first if
`rfkill` shows a soft block.

```bash
sudo install -m755 config/aio-v2/bt-set-address config/aio-v2/bt-sco-hci /usr/local/bin/
sudo install -m644 config/aio-v2/bt-set-address.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now bt-set-address.service
```

## SDR launch and power recovery

Install the launch helpers after setting up GPIO access. The reaper timer
turns off a rail left on by a crashed launcher once no live holder remains.

```bash
sudo install -m755 scripts/sdr/aio-run scripts/sdr/sdr-launch /usr/local/bin/
install -Dm644 config/aio-v2/aio-reap.service ~/.config/systemd/user/aio-reap.service
install -Dm644 config/aio-v2/aio-reap.timer ~/.config/systemd/user/aio-reap.timer
systemctl --user daemon-reload
systemctl --user enable --now aio-reap.timer
sdr-launch sdrpp SDR -- sdrpp --autostart
```

## SatDump on ARM

When building SatDump 1.2.2, apply the AUR `satdump.patch` and build with
`CPATH=/usr/include/lua5.4`. Otherwise sol2 can pick up Lua 5.5 headers and
fail on `LUA_ERRGCMM` or `lua_newstate`. When installing under `/usr/local`,
add `/usr/local/lib` and `/usr/local/lib/satdump/plugins` to the loader's
configuration and run `ldconfig`. Check with `satdump sdr_probe`.
