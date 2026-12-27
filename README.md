# Hemium

A Helium fork for Apple silicon Macs running macOS 15 or later. Blood handles profile setup, extension selection and window controls. Chromium renders pages.

Press **⌥⌘K** to toggle Keyboard-Only Mode or use **View → Keyboard-Only Mode**.

## Build and install

Install Blood 0.0.22, Xcode with Metal, Python 3.13, GNU coreutils, wget and zstd. The first Chromium build can take several hours.

```sh
make check test
make install
```

Open `~/Applications/Hemium.app`. Hemium copies selected Helium settings and extensions into a separate profile. History, cookies and passwords stay in Helium.

The app is locally signed and has no automatic updates.
