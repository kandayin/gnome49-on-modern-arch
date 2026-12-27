# Gnome 49 on Modern Arch Linux

## Note
This is a work-in-progress because Arch is a rolling release. That said, it is working on my machine on 2026-12-26. Patches welcome if you find something out of date.

## Background

Gnome 50 dropped support for X11.  Some of us want to keep using X11 on Arch with Gnome.  Since Arch is a rolling release, there's no way to keep your system secure via updates AND run Gnome + X11 anymore.  This repo attempts to bridge that by downgrading Gnome to version 49 while building against modern updated packages.

## How to

1. Set up some kind of container build tool.  We'll use `podman` in our examples.
1. Clone this repo.
1. Open a terminal and `cd` to where you cloned the repo.
1. Create an `output` directory and make it writable:
1. `mkdir output`
1. `chmod 0777 output`
1. `podman build -v /some/local/path/for/output:/output . -t gnome49`
1. Now install the resulting packages: `cd output && sudo pacman -U $(ls | grep zst | grep -v debug)`

**NOTE**: To avoid re-running the `pacman -U ...` step every time you update your system, you can copy the IgnorePkg line from the [Containerfile](Containerfile) in this repo to your own `/etc/pacman.conf`.

**NOTE**: `xorg-server` 26.1.0 has a RandR regression that crash-loops GNOME 49 on Xorg (gnome-shell aborts with `BadMatch` on `RRSetScreenSize`; see [XORG-26-ISSUE.md](XORG-26-ISSUE.md)). The build in this repo now ships a **patched `xorg-server` 26.1.0** that fixes it, so after `pacman -U`-ing the output packages, keep `xorg-server` and `xorg-server-common` in your `IgnorePkg` so pacman neither replaces the patched build with the repo one nor upgrades past it.

## Debugging

If you get build errors, try adding `--no-cache` after `podman build` before the rest of the flags.

Also check that every expected package actually appeared in `output/`: `RUN` steps that write to the mounted `/output` volume (the final `mv *.zst /output/`) are cached like any other layer, so a cached rebuild can "succeed" without copying anything into your local directory. `--no-cache` fixes it.
