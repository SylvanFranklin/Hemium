<p align="center"><img src="assets/Hemium.png" width="96" alt="Hemium logo"></p>

# Hemium

A keyboard-first [Helium](https://github.com/imputnet/helium) fork for Apple silicon Macs running macOS 15+. Press **⌥⌘K** to toggle Keyboard-Only Mode.

![Hemium vs Helium in milliseconds. Ready 219 vs 233, first page 276 vs 284, reload 29.4 vs 28.8, layout 279 vs 284, HTML 111.0 vs 111.2, JavaScript 466.9 vs 467.7.](assets/performance.png)
![Hemium vs Helium in MiB. Memory 644 vs 664, app size 328.1 vs 327.8.](assets/footprint.png)

[Benchmark](tests/performance.mjs) · [Results](tests/performance.json)

## Install

Requires Blood 0.0.22, Xcode with Metal, Python 3.13, GNU coreutils, wget and zstd. The first build takes several hours.

```sh
make check test install
```

Open `~/Applications/Hemium.app`. Hemium imports selected Helium settings and extensions into a separate profile. History, cookies and passwords stay in Helium. The app is locally signed. Updates are manual.
