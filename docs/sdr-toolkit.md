# SDR toolkit

A software-defined radio kit for the uConsole, sized for a CM4 rather than a
desktop. Pairs with the AIO V2's RTL-SDR (see [aio-v2.md](aio-v2.md)).

```bash
sudo pacman -S --needed rtl_433 multimon-ng inspectrum urh sox viking gqrx \
  python-pipx soapysdr soapyrtlsdr soapyairspy soapyaudio soapyplutosdr \
  hackrf airspy limesuite
pipx install meshtastic
pipx install PyGPSClient
```

## What each tool does

| Tool | Purpose |
|---|---|
| `gqrx` | Graphical receiver — waterfall, demodulation, listening |
| **`urh`** | Universal Radio Hacker — reverse-engineer unknown RF protocols to bits |
| `inspectrum` | Visual analysis of captured signal files |
| `rtl_433` | Decode 433 MHz sensors: weather, tyre pressure, doors |
| `multimon-ng` | Decode POCSAG pagers, APRS, DTMF |
| `sox` | Audio piping between tools |
| `viking` | GPS track / GPX viewer |
| `meshtastic` | LoRa mesh for the board's SX1262 |
| `PyGPSClient` | GPS diagnostics — position, satellites, NMEA |
| SoapySDR + backends | Hardware abstraction for RTL, Airspy, PlutoSDR, HackRF, LimeSDR |

`urh` is the centrepiece for security work: it demodulates an unknown signal,
shows you the bitstream, and helps you work out the encoding — the job you would
otherwise take to a much bigger machine.

## Building ARM64 SDR packages

The repository includes aarch64 recipes in
[`scripts/sdr/pkgs/`](../scripts/sdr/pkgs/) (`sdrpp-git` defaults to PortAudio
for PipeWire and a smaller FFT for the CM4, `meshtasticd-bin` includes full
shared-library dependencies, and `yaml-cpp08-compat` repackages the Debian 13
`libyaml-cpp.so.0.8` binary that `meshtasticd` links against).

On an x86_64 build host, [`scripts/sdr/host-build-packages`](../scripts/sdr/host-build-packages)
builds an Arch Linux ARM sysroot and cross-compiles or repackages `direwolf`,
`gpredict`, `sdrpp-git`, `meshtasticd-bin`, `yaml-cpp08-compat`, and
`libglycin-warmup.so` natively (and checks the resulting ELFs against the sysroot
with `qemu-aarch64`), avoiding ~2-hour native/emulated VM compiles. See
[ARM SDR fixes](aio-sdr-fixes.md#sdr) for native build notes.

## Not available for aarch64

No official ARM packages: `chirp`, `fldigi`, `wsjtx`, `js8call`, `gpredict`,
`welle.io`, `csdr`, `dump1090`. Some have AUR recipes that build; none ship a
binary.

## Remember the rails are off at boot

The AIO V2 radios are GPIO-gated. Power the SDR before any tool will see it:

```bash
sudo aiov2_ctl SDR on
rtl_test -t
```
