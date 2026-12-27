# Issue: GNOME on Xorg crash-loops with xorg-server 26.1.x

## Symptom

After logging in at GDM and selecting **GNOME on Xorg**, the screen goes black /
appears to hang at the transition to the desktop. Wayland sessions are unaffected.

It is **not a hang**. `gnome-shell` aborts repeatedly at startup and systemd
gives up after the start limit is hit, so the session manager runs with no shell:

```
gnome-shell[2433]: Received an X Window System error.
  The error was 'BadMatch (invalid parameter attributes)'.
  (Details: serial 326 error_code 8 request_code 140 (RANDR) minor_code 7)
systemd[2218]: org.gnome.Shell@x11.service: Start request repeated too quickly.
systemd[2218]: Failed to start GNOME Shell on X11.
```

Three core dumps per login attempt (`coredumpctl list` shows the gnome-shell
SIGABRTs). The GDM greeter's X11 session fails the same way.

## Root cause

`RANDR minor_code 7` is **`RRSetScreenSize`** (see `X11/extensions/randr.h`).
The core-dump backtrace shows the crash happens during mutter's initial
monitor setup:

```
meta_context_setup
  -> meta_monitor_manager_ensure_configured
    -> XRRSetOutputPrimary (flushes the pending RRSetScreenSize request)
      -> _XError -> g_error -> abort
```

Mutter 49's X11 backend resizes the X screen for the initial (dual-monitor)
layout; **X.Org server 26.1.0 rejects that request with `BadMatch`**, and mutter
treats the X error as fatal.

This is a regression introduced by the `xorg-server 21.1.26 -> 26.1.0` major
version bump. It is *not* caused by broken GNOME packages or the NVIDIA
driver: the X server itself initializes the GPU and both monitors fine
(DRI2 setup completes), and reinstalling the GNOME 49 stack does not help.

### A/B evidence (walt-arch, nvidia 620.85.02, RTX 4070 SUPER, dual monitors)

| | Dec 13 / Dec 18 sessions | Dec 26 attempts |
|---|---|---|
| X server | 1.21.1.26 | 1.26.1 |
| gnome-shell / mutter | 49.5 (repo builds) | 49.5 (reinstalled, same) |
| GPU, driver, monitors, experimental features | identical | identical |
| Result | worked | crash-loop on `RRSetScreenSize` |

Timeline:

- **Dec 18 22:21** - X session logged in and ran fine on X server 1.21.1.26.
- **Dec 18 22:22** - full system upgrade installed `xorg-server 26.1.0-4`
  (plus `xorg-server-common`, `xorg-xwayland 26.1.0`, rebuilt
  `xf86-input-libinput`). The already-running session kept using the old
  server binary in memory, so the breakage only appeared at the next login.
- **Dec 26** - every X11 login crash-loops with `BadMatch` on X server 1.26.1,
  including after reinstalling gdm/gnome-shell/mutter 49.5.

Since GNOME upstream is dropping X11 entirely, a workaround on the mutter side
is not going to arrive; the server side, however, can be fixed (see below).

### Precise root cause (upstream xserver commit)

The regression is xorg-server commit `4165516ac` ("randr: do full transform when
checking SetScreenSize size", MR !1971), new in 26.1.0 and unfixed on main at the
time of writing. `ProcRRSetScreenSize()` now validates the requested screen size
by transforming the CRTC extent with `crtc->f_transform`, but builds the box at
`(crtc->x, crtc->y)` — while `f_transform` *already includes* that offset (it
maps mode coordinates to screen coordinates, see `RRTransformCompute()` and the
correct usage in `cursor_bounds()`). The offset is therefore applied twice, so
**any CRTC not positioned at (0, 0) makes even a fitting screen size fail with
`BadMatch`** (e.g. a 1920x1080 CRTC at x=1920 on a 3840x1080 dual-monitor
screen computes x2 = 5760 > 3840). CRTCs at the origin still pass, which is why
single-monitor setups and the pre-session server startup look healthy.

## Fix

The build in this repo ships a patched `xorg-server` 26.1.0.
`patches/xorg-server-rrscreensize-double-crtc-offset.patch` transforms the
source extent `(0, 0, mode w, mode h)` instead, which reduces exactly to the
pre-26.1 behavior for plain translated CRTCs while keeping the intended
rotation/scale handling. After building, install the patched packages with the
usual `pacman -U` step and keep `xorg-server xorg-server-common` in `IgnorePkg`
so pacman does not replace them with the (broken) repo build.

### Alternative: pin to 21.1.x

If you would rather not run a locally built X server, pin to the last 21.1.x
release instead, alongside the existing GNOME `IgnorePkg` holds:

1. Downgrade from the pacman cache (or Arch Linux Archive):

   ```sh
   sudo pacman -U /var/cache/pacman/pkg/xorg-server-21.1.26-1-x86_64.pkg.tar.zst \
                  /var/cache/pacman/pkg/xorg-server-common-21.1.26-1-x86_64.pkg.tar.zst
   ```

2. Extend the hold in `/etc/pacman.conf`:

   ```
   IgnorePkg = gdm gnome-session gnome-shell gnome-shell-docs libgdm mutter \
               mutter-devkit mutter-docs xorg-server xorg-server-common
   ```

3. Re-login on GNOME on Xorg.
