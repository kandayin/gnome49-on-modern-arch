from archlinux

# xorg-server/-common are installed unpatched here only to bootstrap makedepends that require
# xorg-server-common (setxkbmap, xkbcomp, ...); the patched xorg-server build below replaces them.
run pacman -Sy --noconfirm --needed archlinux-keyring base-devel git cargo devtools cmake xorg-server xorg-server-common
run pacman-key --init

# ensure that we don't install pre-built versions of the packages we build
run sed -i 's/#IgnorePkg   =/IgnorePkg = gdm gnome-session gnome-shell gnome-shell-docs libgdm mutter mutter-devkit mutter-docs xorg-server xorg-server-common/' /etc/pacman.conf

run useradd -m localuser
run echo "localuser ALL=NOPASSWD: ALL" > /etc/sudoers.d/localuser
user localuser

# various things builds need
run mkdir -p ~/.gnupg
run echo "keyserver-options auto-key-retrieve" >> ~/.gnupg/gpg.conf

run sudo sh -c 'printf "C.UTF-8 UTF-8\nen_CA.UTF-8 UTF-8\nen_US.UTF-8 UTF-8\n" > /etc/locale.gen'
run sudo locale-gen --purge C.UTF-8 en_CA.UTF-8 en_US.UTF-8

run sudo sh -c "echo 1j90rjffnu9wfej012j812e1r2nm08j8 > /etc/machine-id"

# xorg-server 26.1.0 upstream commit 4165516ac ("randr: do full transform when checking SetScreenSize
# size") double-counts the CRTC x/y offset when validating RRSetScreenSize: the box handed to
# crtc->f_transform is built at (crtc->x, crtc->y) but that transform already includes the offset, so
# any CRTC not at (0, 0) rejects every fitting screen size with BadMatch. gnome-shell's X11 backend
# hits this during initial monitor setup (dual monitor), treats the untrapped X error as fatal, and
# crash-loops GNOME on Xorg; see XORG-26-ISSUE.md. Upstream has not fixed it as of 26.1.0/main, so we
# ship a patched xorg-server. Built first because gnome-session's deps otherwise pull in the repo's
# (unpatched, IgnorePkg'd) xorg-server.
copy patches/xorg-server-rrscreensize-double-crtc-offset.patch /patches/

workdir /home/localuser/pkgctl
run pkgctl repo clone --protocol=https xorg-server
workdir /home/localuser/pkgctl/xorg-server
run git checkout 26.1.0-4
run sed -i 's/^build() {/prepare() {\n  cd ${pkgbase}\n  git apply -p1 \/patches\/xorg-server-rrscreensize-double-crtc-offset.patch\n}\n\nbuild() {/' PKGBUILD
run makepkg -si --noconfirm
run mv *.zst /output/

# mutter 49 defines G_DEFINE_AUTOPTR_CLEANUP_FUNC (PangoRenderer) in clutter-pango-private.h with no
# guard, but pango >= 1.57.2 defines that same cleanup function in pango-renderer.h, so the build
# dies with a redefinition error. Upstream fixed it in ba64e055b515, after the 49.x branch point.
# Without this patch mutter 49 needs pango <= 1.57.1, which then drags in gtk4 <= 4.23.1 (gtk4
# >= 4.23.2 requires pango >= 1.58) and libadwaita <= 1.9.4 (needs gtk4 >= 4.23.1)
copy patches/mutter-pango-autoptr-cleanup.patch /patches/

workdir /home/localuser/pkgctl
run pkgctl repo clone --protocol=https mutter
workdir /home/localuser/pkgctl/mutter
run git checkout 49.5-1
run sed -i 's/local meson_options=(/local meson_options=( -D x11=true/' PKGBUILD
run sed -i '/^  cd mutter$/a\  git apply -p1 /patches/mutter-pango-autoptr-cleanup.patch' PKGBUILD
run makepkg -si --noconfirm
run mv *.zst /output/

workdir /home/localuser/pkgctl
run pkgctl repo clone --protocol=https gnome-session
workdir /home/localuser/pkgctl/gnome-session
run git checkout 49.2-1
run sed -i 's/local meson_options=(/local meson_options=( -D x11=true/' PKGBUILD
run makepkg -si --noconfirm
run mv *.zst /output/

# gnome-shell 49's calendar-server hands i_cal_property_get_dt{start,end} to get_time_from_property()
# as ICalTime *(*)(ICalProperty *), but libical >= 4 made those parameters const, which gcc >= 14
# rejects as -Wincompatible-pointer-types. Upstream fixed it in b34766f3992c, after 49.x branched.
# Without this patch gnome-shell 49 needs libical <= 3.x, and since libical 4 bumped its sonames
# (libical-glib.so.3 became libical-glib.so.4.0) shipping libical 3 breaks every repo package built
# against libical 4, e.g. gnome-calendar and /usr/lib/bluetooth/obexd. It would also force us to
# rebuild evolution-data-server against libical 3 so that libecal matches
copy patches/gnome-shell-libical4-const-props.patch /patches/

workdir /home/localuser/pkgctl
run pkgctl repo clone --protocol=https gnome-shell
workdir /home/localuser/pkgctl/gnome-shell
run git checkout 1-49.5-1
run sed -i '/^  cd \$pkgbase$/a\  git apply -p1 /patches/gnome-shell-libical4-const-props.patch' PKGBUILD
run makepkg -si --noconfirm
run mv *.zst /output/

workdir /home/localuser/pkgctl
run pkgctl repo clone --protocol=https gdm
workdir /home/localuser/pkgctl/gdm
run git checkout 49.2-1
run sed -i 's/local meson_options=(/local meson_options=( -D x11-support=true/' PKGBUILD
run makepkg -si --noconfirm
run mv *.zst /output/
