#!/usr/bin/env bash
# Build the IsraelOS live ISO. Run on Arch: sudo ./build.sh
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }
pacman -S --needed --noconfirm archiso base-devel git

BROWSER=chromium  # the installed system swaps to Google Chrome on first boot
here=$(cd "$(dirname "$0")" && pwd)
profile="$here/profile"
root="$profile/airootfs"
[[ -f $here/wallpaper.png ]] || { echo "wallpaper.png must be next to build.sh" >&2; exit 1; }

rm -rf "$profile" "$here/work"
cp -r /usr/share/archiso/configs/releng "$profile"

cat >>"$profile/packages.x86_64" <<'EOF'
plasma-meta
sddm
konsole
dolphin
networkmanager
pipewire-jack
pipewire-pulse
wireplumber
noto-fonts
noto-fonts-emoji
ttf-dejavu
sudo
plymouth
kdialog
libnotify
python
qt6-tools
squashfs-tools
grub
efibootmgr
os-prober
calamares
flatpak
snapd
apparmor
yay-bin
shelly-bin
libxss
libxtst
ttf-liberation
xdg-utils
base-devel
git
EOF

sed -i \
  -e 's/^iso_name=.*/iso_name="israelos"/' \
  -e 's/^iso_label=.*/iso_label="ISRAELOS_$(date +%Y%m)"/' \
  -e 's/^iso_application=.*/iso_application="IsraelOS Live"/' \
  "$profile/profiledef.sh"
echo 'file_permissions["/etc/sudoers.d/10-live"]="0:0:0440"' >>"$profile/profiledef.sh"

mkdir -p "$root"/etc/{pacman.d/hooks,sysusers.d,tmpfiles.d,sudoers.d,sddm.conf.d,xdg,X11/xorg.conf.d,systemd/system/multi-user.target.wants}

# Google Chrome: build from the AUR as an unprivileged user, serve from a local repo
aur=$(mktemp -d)
trap 'rm -rf "$aur"' EXIT
chmod 755 "$aur"
chown nobody "$aur"
mkdir "$aur/repo"

# Calamares and snapd compile from source: dependencies are installed as root, the build runs as nobody
as_nobody() { runuser -u nobody -- env HOME="$aur" bash -c "cd \"\$HOME\" && $1"; }
for pkg in calamares snapd shelly-bin; do
  as_nobody "git clone --depth 1 https://aur.archlinux.org/$pkg.git"
  info=$(as_nobody "cd $pkg && makepkg --printsrcinfo")
  # skip the package's own sub-packages, which are not in any repo yet
  deps=$(awk -F' = ' '
    /^pkgname = / { own[$2] }
    /^\t(make)?depends(_x86_64)? = / { deps[$2] }
    END { for (d in deps) { n = d; sub(/[<>=].*/, "", n); if (!(n in own)) print d } }' <<<"$info")
  # shellcheck disable=SC2086
  pacman -S --needed --noconfirm --asdeps $deps
  # import the source signing keys the package asks for, if any
  for key in $(awk -F' = ' '/^\tvalidpgpkeys = /{print $2}' <<<"$info"); do
    as_nobody "cat $pkg/keys/pgp/$key.asc 2>/dev/null | gpg --import || gpg --keyserver keyserver.ubuntu.com --recv-keys $key"
  done
  as_nobody "cd $pkg && makepkg"
  cp "$aur/$pkg/$pkg"-*.pkg.tar.zst "$aur/repo/"
done

# yay, prebuilt
as_nobody 'git clone --depth 1 https://aur.archlinux.org/yay-bin.git && cd yay-bin && makepkg -d'
cp "$aur"/yay-bin/yay-bin-*.pkg.tar.zst "$aur/repo/"
repo-add "$aur/repo/israelos.db.tar.gz" "$aur"/repo/*.pkg.tar.zst
printf '\n[israelos]\nSigLevel = Optional TrustAll\nServer = file://%s\n' "$aur/repo" >>"$profile/pacman.conf"
echo "$BROWSER" >>"$profile/packages.x86_64"

# Default browser
cat >"$root/etc/xdg/mimeapps.list" <<EOF
[Default Applications]
x-scheme-handler/http=$BROWSER.desktop
x-scheme-handler/https=$BROWSER.desktop
text/html=$BROWSER.desktop
application/xhtml+xml=$BROWSER.desktop
x-scheme-handler/snap=snap-store_snap-store.desktop
x-scheme-handler/appstream=snap-store_snap-store.desktop
EOF
printf '[General]\nBrowserApplication=%s.desktop\n' "$BROWSER" >"$root/etc/xdg/kdeglobals"
# No KWallet password prompt when Chrome first starts
printf '[Wallet]\nEnabled=false\n' >"$root/etc/xdg/kwalletrc"

# Wallpaper, applied at login
install -Dm644 "$here/wallpaper.png" "$root/usr/share/backgrounds/israelos.png"
mkdir -p "$root/usr/local/bin" "$root/etc/xdg/autostart"
cat >"$root/usr/local/bin/israelos-wallpaper" <<'EOF'
#!/bin/sh
done_flag="$HOME/.config/israelos-wallpaper-done"
[ -e "$done_flag" ] && exit 0
# plasmashell may still be starting, so retry
for _ in $(seq 30); do
  sleep 2
  plasma-apply-wallpaperimage /usr/share/backgrounds/israelos.png && { touch "$done_flag"; exit 0; }
done
exit 1
EOF
echo 'file_permissions["/usr/local/bin/israelos-wallpaper"]="0:0:755"' >>"$profile/profiledef.sh"
cat >"$root/etc/xdg/autostart/israelos-wallpaper.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=IsraelOS wallpaper
Exec=/usr/local/bin/israelos-wallpaper
OnlyShowIn=KDE;
EOF

# Boot splash (Plymouth) and Plasma splash: flag logo with a spinning Star of David
theme="$root/usr/share/plymouth/themes/israelos"
splash="$root/usr/share/plasma/look-and-feel/israelos"
mkdir -p "$theme" "$splash/contents/splash/images" "$root/etc/plymouth"

base64 -d >"$theme/logo.png" <<'EOF'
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
EOF
base64 -d >"$theme/star.png" <<'EOF'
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
kOgl6IMAAAAASUVORK5CYII=
EOF
cp "$theme"/{logo,star}.png "$splash/contents/splash/images/"

cat >"$theme/israelos.plymouth" <<'EOF'
[Plymouth Theme]
Name=IsraelOS
ModuleName=script

[script]
ImageDir=/usr/share/plymouth/themes/israelos
ScriptFile=/usr/share/plymouth/themes/israelos/israelos.script
EOF

cat >"$theme/israelos.script" <<'EOF'
Window.SetBackgroundTopColor(0, 0, 0);
Window.SetBackgroundBottomColor(0, 0, 0);

logo.image = Image("logo.png");
logo.sprite = Sprite(logo.image);
logo.sprite.SetX(Window.GetWidth() / 2 - logo.image.GetWidth() / 2);
logo.sprite.SetY(Window.GetHeight() / 2 - logo.image.GetHeight());

star.image = Image("star.png");
star.sprite = Sprite();
angle = 0;

fun refresh() {
    angle += 0.05;
    img = star.image.Rotate(angle);
    star.sprite.SetImage(img);
    star.sprite.SetX(Window.GetWidth() / 2 - img.GetWidth() / 2);
    star.sprite.SetY(Window.GetHeight() / 2 + 100 - img.GetHeight() / 2);
}
Plymouth.SetRefreshFunction(refresh);
EOF

printf '[Daemon]\nTheme=israelos\nShowDelay=0\n' >"$root/etc/plymouth/plymouthd.conf"
sed -i '/^HOOKS=/ s/\budev\b/udev plymouth/' "$profile/airootfs/etc/mkinitcpio.conf.d/archiso.conf"
grep -q '^HOOKS=.*plymouth' "$profile/airootfs/etc/mkinitcpio.conf.d/archiso.conf" ||
  { echo "could not add the plymouth hook" >&2; exit 1; }
find "$profile"/{syslinux,efiboot,grub} -type f -exec \
  sed -i '/archisobasedir=/ s/$/ quiet splash loglevel=3 copytoram=n/' {} +

cat >"$splash/metadata.json" <<'EOF'
{ "KPackageStructure": "Plasma/LookAndFeel", "KPlugin": { "Id": "israelos", "Name": "IsraelOS" } }
EOF
cat >"$splash/contents/splash/Splash.qml" <<'EOF'
import QtQuick

Rectangle {
    color: "black"
    property int stage

    Image {
        source: "images/logo.png"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.verticalCenter
    }
    Image {
        source: "images/star.png"
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height / 2 + 40
        RotationAnimator on rotation {
            from: 0; to: 360; duration: 2000
            loops: Animation.Infinite
        }
    }
}
EOF
printf '[KSplash]\nEngine=KSplashQML\nTheme=israelos\n' >"$root/etc/xdg/ksplashrc"

# Full-width panel instead of a floating one
cat >"$root/etc/pacman.d/hooks/47-israelos-panel.hook" <<'EOF'
# remove from airootfs!
[Trigger]
Operation = Install
Type = Path
Target = usr/share/plasma/layout-templates/org.kde.plasma.desktop.defaultPanel/contents/layout.js

[Action]
Description = Making the panel full width
When = PostTransaction
Exec = /bin/sh -c "cat /usr/local/share/israelos-panel.js >> /usr/share/plasma/layout-templates/org.kde.plasma.desktop.defaultPanel/contents/layout.js"
EOF

# Shabbat reminders, timed by sunset in Jerusalem
cat >"$root/usr/local/bin/israelos-shabbat" <<'EOF'
#!/usr/bin/env python3
import math, os, subprocess, time
from datetime import datetime, timedelta, timezone

LAT, LON = 31.778, 35.235  # Jerusalem: change for your city
CANDLES = 40               # minutes before sunset

def sun(day, zenith):
    """Evening time when the sun reaches this zenith angle (NOAA formula)."""
    g = 2 * math.pi / 365 * (day.timetuple().tm_yday - 0.5)
    eq = 229.18 * (0.000075 + 0.001868 * math.cos(g) - 0.032077 * math.sin(g)
                   - 0.014615 * math.cos(2 * g) - 0.040849 * math.sin(2 * g))
    dec = (0.006918 - 0.399912 * math.cos(g) + 0.070257 * math.sin(g)
           - 0.006758 * math.cos(2 * g) + 0.000907 * math.sin(2 * g)
           - 0.002697 * math.cos(3 * g) + 0.00148 * math.sin(3 * g))
    lat = math.radians(LAT)
    ha = math.degrees(math.acos(math.cos(math.radians(zenith)) / (math.cos(lat) * math.cos(dec))
                                - math.tan(lat) * math.tan(dec)))
    minutes = 720 - 4 * (LON - ha) - eq
    midnight = datetime(day.year, day.month, day.day, tzinfo=timezone.utc)
    return (midnight + timedelta(minutes=minutes)).astimezone()

def state(now):
    day = now.date()
    if now.weekday() == 4:
        start = sun(day, 90.833) - timedelta(minutes=CANDLES)
        return ("friday", start) if now < start else ("shabbat", start)
    if now.weekday() == 5:
        end = sun(day, 98.5)
        return ("shabbat", end) if now < end else ("over", end)
    return ("none", None)

def main():
    he = os.environ.get("LANG", "").startswith("he")
    last = None
    time.sleep(15)
    while True:
        name, at = state(datetime.now().astimezone())
        if name != last:
            if name == "friday":
                text = (f"שבת נכנסת בשעה {at:%H:%M}. זכרו לכבות מחשבים ומכשירים." if he else
                        f"Shabbat starts at {at:%H:%M}. Remember to turn off your PCs and devices.")
                subprocess.run(["notify-send", "-u", "critical", "IsraelOS", text])
            elif name == "shabbat":
                text = ("שבת עכשיו. נא לכבות את המחשב ומכשירים נוספים." if he else
                        "It is Shabbat. Please turn off your PC and other devices.")
                subprocess.Popen(["kdialog", "--title", "IsraelOS", "--sorry", text])
            elif name == "over" and last == "shabbat":
                subprocess.run(["notify-send", "IsraelOS", "שבוע טוב" if he else "Shabbat is over. Shavua tov!"])
            last = name
        time.sleep(60)

if __name__ == "__main__":
    main()
EOF
echo 'file_permissions["/usr/local/bin/israelos-shabbat"]="0:0:755"' >>"$profile/profiledef.sh"
cat >"$root/etc/xdg/autostart/israelos-shabbat.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=IsraelOS Shabbat reminder
Exec=/usr/local/bin/israelos-shabbat
OnlyShowIn=KDE;
EOF

# Israeli mirror first
cat >"$root/etc/pacman.d/hooks/48-israelos-mirror.hook" <<'EOF'
# remove from airootfs!
[Trigger]
Operation = Install
Type = Package
Target = pacman-mirrorlist

[Action]
Description = Adding the ISOC-IL mirror
When = PostTransaction
Exec = /bin/sh -c "sed -i '1i Server = https://mirror.isoc.org.il/pub/archlinux/$repo/os/$arch' /etc/pacman.d/mirrorlist"
EOF

# Israeli holidays and the Hebrew date in the panel calendar
printf '[General]\nselectedRegions=il_en-us,il_he\n' >"$root/etc/xdg/plasma_calendar_holiday_regions"
printf '[General]\ncalendarSystem=Hebrew\n' >"$root/etc/xdg/plasma_calendar_alternatecalendar"
mkdir -p "$root/usr/local/share"
cat >"$root/usr/local/share/israelos-panel.js" <<'EOF'

panel.floating = false;
panel.widgets("org.kde.plasma.icontasks").forEach(function (tasks) {
    tasks.currentConfigGroup = ["General"];
    tasks.writeConfig("launchers", ["preferred://filemanager", "preferred://browser",
        "applications:systemsettings.desktop", "applications:snap-store_snap-store.desktop"]);
});
panel.widgets("org.kde.plasma.digitalclock").forEach(function (clock) {
    clock.currentConfigGroup = ["Appearance"];
    clock.writeConfig("enabledCalendarPlugins", ["holidaysevents", "alternatecalendar"]);
});
EOF

# Live session: ask for the language, put the installer on the desktop
mkdir -p "$root/usr/local/share/applications"
cat >"$root/usr/local/share/applications/israelos-install.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Install IsraelOS
Name[he]=התקנת IsraelOS
Icon=system-software-install
Exec=sh -c "sudo -E calamares"
Terminal=false
EOF
cat >"$root/usr/local/bin/israelos-welcome" <<'EOF'
#!/bin/sh
[ "$(id -un)" = live ] || exit 0
mkdir -p "$HOME/Desktop" "$HOME/.config"
install -m755 /usr/local/share/applications/israelos-install.desktop "$HOME/Desktop/"
flag="$HOME/.config/israelos-language"
[ -e "$flag" ] && exit 0
choice=$(kdialog --title IsraelOS --menu "Choose your language / בחרו שפה" en English he עברית) || exit 0
echo "$choice" >"$flag"
[ "$choice" = he ] || exit 0
cat >"$HOME/.config/plasma-localerc" <<'CONF'
[Formats]
LANG=he_IL.UTF-8
LC_TIME=he_IL.UTF-8
LC_MEASUREMENT=he_IL.UTF-8
LC_PAPER=he_IL.UTF-8
LC_MONETARY=he_IL.UTF-8

[Translations]
LANGUAGE=he
CONF
qdbus6 org.kde.Shutdown /Shutdown org.kde.Shutdown.logout
EOF
cat >"$root/etc/xdg/autostart/israelos-welcome.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=IsraelOS welcome
Exec=/usr/local/bin/israelos-welcome
OnlyShowIn=KDE;
EOF

# Runs inside the installed system: remove everything that is live-only
cat >"$root/usr/local/bin/israelos-cleanup" <<'EOF'
#!/bin/sh
set -e
# the ISO build empties /boot, so put the kernel back
for k in /usr/lib/modules/*/vmlinuz; do install -Dm644 "$k" /boot/vmlinuz-linux; done
rm -f /etc/mkinitcpio.conf.d/archiso.conf
printf '%s\n' 'ALL_kver="/boot/vmlinuz-linux"' "PRESETS=('default')" \
  'default_image="/boot/initramfs-linux.img"' >/etc/mkinitcpio.d/linux.preset

if id live >/dev/null 2>&1; then userdel live; fi
rm -rf /home/live
passwd -l root
rm -f /etc/sysusers.d/live.conf /etc/tmpfiles.d/live.conf /etc/sudoers.d/10-live \
  /etc/sddm.conf.d/autologin.conf /etc/xdg/kscreenlockerrc /etc/xdg/kwalletrc \
  /etc/ssh/sshd_config.d/10-archiso.conf /etc/motd \
  /etc/systemd/journald.conf.d/volatile-storage.conf \
  /etc/systemd/logind.conf.d/do-not-suspend.conf \
  /etc/systemd/system-generators/systemd-gpt-auto-generator \
  /etc/systemd/system/getty@tty1.service.d/autologin.conf \
  /root/.automated_script.sh /root/.zlogin

for u in sshd iwd choose-mirror livecd-talk livecd-alsa-unmuter pacman-init \
  cloud-init-local cloud-init-main cloud-init-network cloud-config cloud-final; do
  systemctl disable "$u.service" 2>/dev/null || true
done
rm -f /etc/systemd/system/etc-pacman.d-gnupg.mount /etc/systemd/system/pacman-init.service
pacman-key --init
pacman-key --populate archlinux

rm -f /usr/local/bin/israelos-welcome /etc/xdg/autostart/israelos-welcome.desktop \
  /usr/local/share/applications/israelos-install.desktop
pacman -R --noconfirm calamares
rm -rf /etc/calamares
EOF
for f in israelos-welcome israelos-cleanup; do
  echo "file_permissions[\"/usr/local/bin/$f\"]=\"0:0:755\"" >>"$profile/profiledef.sh"
done

# Installer settings
cala="$root/etc/calamares"
mkdir -p "$cala/modules" "$cala/branding/israelos"
cat >"$cala/settings.conf" <<'EOF'
---
modules-search: [ local ]
sequence:
  - show: [ welcome, locale, keyboard, partition, users, summary ]
  - exec:
      [ partition, mount, unpackfs, machineid, fstab, locale, keyboard, localecfg,
        shellprocess, users, displaymanager, networkcfg, hwclock, services-systemd,
        grubcfg, initcpiocfg, initcpio, bootloader, umount ]
  - show: [ finished ]
branding: israelos
prompt-install: true
dont-chroot: false
EOF
mod() { cat >"$cala/modules/$1.conf"; }
mod welcome <<'EOF'
---
requirements:
  requiredStorage: 15
  requiredRam: 2
  check: [ storage, ram, root ]
  required: [ storage, ram, root ]
EOF
mod locale <<'EOF'
---
region: "Asia"
zone: "Jerusalem"
EOF
mod partition <<'EOF'
---
efi:
  mountPoint: "/boot/efi"
defaultFileSystemType: "ext4"
EOF
mod mount <<'EOF'
---
extraMounts:
  - { device: proc, fs: proc, mountPoint: /proc }
  - { device: sys, fs: sysfs, mountPoint: /sys }
  - { device: /dev, mountPoint: /dev, options: [ bind ] }
  - { device: tmpfs, fs: tmpfs, mountPoint: /run }
  - { device: /run/udev, mountPoint: /run/udev, options: [ bind ] }
  - { device: efivarfs, fs: efivarfs, mountPoint: /sys/firmware/efi/efivars, efi: true }
EOF
mod unpackfs <<'EOF'
---
unpack:
  - source: /run/archiso/bootmnt/arch/x86_64/airootfs.sfs
    sourcefs: squashfs
    destination: ""
EOF
mod shellprocess <<'EOF'
---
dontChroot: false
timeout: 600
script:
  - /usr/local/bin/israelos-cleanup
EOF
mod users <<'EOF'
---
defaultGroups: [ wheel ]
sudoersGroup: wheel
setRootPassword: false
doAutologin: false
displayAutologin: false
user:
  shell: /bin/bash
EOF
mod displaymanager <<'EOF'
---
displaymanagers: [ sddm ]
basicSetup: false
EOF
mod services-systemd <<'EOF'
---
units:
  - { name: sddm.service, action: enable, mandatory: true }
  - { name: NetworkManager.service, action: enable, mandatory: true }
EOF
mod grubcfg <<'EOF'
---
overwrite: false
kernel_params: [ "quiet", "loglevel=3", "lsm=landlock,lockdown,yama,integrity,apparmor,bpf" ]
defaults:
  GRUB_TIMEOUT: 3
EOF
mod initcpio <<'EOF'
---
kernel: linux
EOF
mod bootloader <<'EOF'
---
efiBootLoader: "grub"
grubInstall: "grub-install"
grubMkconfig: "grub-mkconfig"
grubCfg: "/boot/grub/grub.cfg"
grubProbe: "grub-probe"
efiBootMgr: "efibootmgr"
installEFIFallback: true
EOF

cp "$theme/logo.png" "$cala/branding/israelos/"
cat >"$cala/branding/israelos/branding.desc" <<'EOF'
---
componentName: israelos
strings:
  productName: IsraelOS
  shortProductName: IsraelOS
  version: rolling
  shortVersion: rolling
  versionedName: IsraelOS
  shortVersionedName: IsraelOS
  bootloaderEntryName: IsraelOS
images:
  productLogo: "logo.png"
  productIcon: "logo.png"
style:
  SidebarBackground: "#0038b8"
  SidebarText: "#ffffff"
  SidebarTextCurrent: "#0038b8"
  SidebarBackgroundCurrent: "#ffffff"
slideshow: "show.qml"
slideshowAPI: 2
EOF
cat >"$cala/branding/israelos/show.qml" <<'EOF'
import QtQuick
import calamares.slideshow 1.0

Presentation {
    Slide {
        Image { source: "logo.png"; anchors.centerIn: parent }
    }
}
EOF

# KDE usage statistics at the highest level (users can turn it down in System Settings)
printf '[Global]\nFeedbackLevel=64\n' >"$root/etc/xdg/PlasmaUserFeedback"

# Boot menu branding (BIOS and UEFI)
base64 -d >"$profile/syslinux/splash.png" <<'EOF'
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
AwAAAhgAAAIYAAACGAAAEMAAABDAAACAAAYAgAAGAADCbEhY1Juy+VOn6fypCV+doNBe/4+ywMVF
eMsSXOxk7W9+zSJssLzmHxdncSkdUj6F5f4piKiJqkYuLiCAsWDR2dtOOw9AmBAYBDCWjjRPXg1g
NTGd9/MNi2oisqDFRXjLElzsZO1vfs3iv2UJLi6RQ8qnsNw/hYHisjptcXEBAYwFy1149V5dVWz+
zzcsDmT0Ahbf/BbR+dVy8xdfu5bFWXzr1bXb4KXxliW42Mna+RRWgk9BxFQctUp4i5oR4PXOu+qp
fzd0AVg8ZiIqtWrrK5/cmKMBAhgLvl7QWAUsYTNnzhw1ahTHAcJjSADATS0IYAAACGAAAEAAAwBA
AAMAAAIYAAACGAAAEMAAABDAAACAAAYAgACGMGoPABDAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIAVyf8H
jrvyjmSGJqcAAAAASUVORK5CYII=
EOF
find "$profile"/{syslinux,efiboot,grub} -type f -name '*.c*f*' -exec \
  sed -i -e 's/Arch Linux install medium/IsraelOS/g' -e 's/Arch Linux/IsraelOS/g' {} +

# Flatpak with Flathub
mkdir -p "$root/etc/flatpak/remotes.d"
curl -fsSL -o "$root/etc/flatpak/remotes.d/flathub.flatpakrepo" \
  https://dl.flathub.org/repo/flathub.flatpakrepo

# Snap, with AppArmor so snaps are confined
lsm='lsm=landlock,lockdown,yama,integrity,apparmor,bpf'
find "$profile"/{syslinux,efiboot,grub} -type f -exec \
  sed -i "/archisobasedir=/ s/\$/ $lsm/" {} +
mkdir -p "$root"/etc/systemd/system/{sockets.target.wants,multi-user.target.wants}
ln -s /var/lib/snapd/snap "$root/snap"
ln -sf /usr/lib/systemd/system/snapd.socket "$root/etc/systemd/system/sockets.target.wants/snapd.socket"
for unit in apparmor snapd.apparmor; do
  ln -sf "/usr/lib/systemd/system/$unit.service" "$root/etc/systemd/system/multi-user.target.wants/$unit.service"
done

# Snap Store needs a running snapd, so the installed system fetches it on first boot
cat >"$root/etc/systemd/system/israelos-snap-store.service" <<'EOF'
[Unit]
Description=Install the Snap Store on first boot
Wants=network-online.target
After=network-online.target snapd.socket
ConditionKernelCommandLine=!archisobasedir
ConditionPathExists=!/var/lib/israelos-snap-store-done

[Service]
Type=oneshot
ExecStart=/usr/bin/snap wait system seed.loaded
ExecStart=/usr/bin/snap install snap-store
ExecStart=/usr/bin/touch /var/lib/israelos-snap-store-done
Restart=on-failure
RestartSec=60

[Install]
WantedBy=multi-user.target
EOF
ln -sf /etc/systemd/system/israelos-snap-store.service \
  "$root/etc/systemd/system/multi-user.target.wants/israelos-snap-store.service"

# Google Chrome is not in the ISO: the installed system gets it from Google on first boot
cat >"$root/usr/local/bin/israelos-chrome" <<'EOF'
#!/bin/sh
set -e
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
chown nobody "$tmp"
runuser -u nobody -- env HOME="$tmp" bash -c \
  'cd "$HOME" && git clone --depth 1 https://aur.archlinux.org/google-chrome.git && cd google-chrome && makepkg -d'
pacman -U --noconfirm "$tmp"/google-chrome/google-chrome-*.pkg.tar.zst
sed -i 's/chromium\.desktop/google-chrome.desktop/g' /etc/xdg/mimeapps.list /etc/xdg/kdeglobals
pacman -R --noconfirm chromium || true
touch /var/lib/israelos-chrome-done
EOF
echo 'file_permissions["/usr/local/bin/israelos-chrome"]="0:0:755"' >>"$profile/profiledef.sh"
cat >"$root/etc/systemd/system/israelos-chrome.service" <<'EOF'
[Unit]
Description=Install Google Chrome on first boot
Wants=network-online.target
After=network-online.target
ConditionKernelCommandLine=!archisobasedir
ConditionPathExists=!/var/lib/israelos-chrome-done

[Service]
Type=oneshot
ExecStart=/usr/local/bin/israelos-chrome
Restart=on-failure
RestartSec=60

[Install]
WantedBy=multi-user.target
EOF
ln -sf /etc/systemd/system/israelos-chrome.service \
  "$root/etc/systemd/system/multi-user.target.wants/israelos-chrome.service"

# Timezone, locale, hostname
ln -sf /usr/share/zoneinfo/Asia/Jerusalem "$root/etc/localtime"
printf 'LANG=en_US.UTF-8\n' >"$root/etc/locale.conf"
for v in TIME MEASUREMENT PAPER MONETARY; do
  echo "LC_$v=en_IL.UTF-8" >>"$root/etc/locale.conf"
done
echo 'israelos' >"$root/etc/hostname"

cat >"$root/etc/pacman.d/hooks/45-israelos-locale.hook" <<'EOF'
# remove from airootfs!
[Trigger]
Operation = Install
Type = Package
Target = glibc

[Action]
Description = Generating locales
When = PostTransaction
Exec = /bin/sh -c "sed -i -E 's/^#((en_US\.UTF-8|en_IL|he_IL\.UTF-8|ar_JO\.UTF-8) UTF-8)/\1/' /etc/locale.gen && locale-gen"
EOF

cat >"$root/etc/pacman.d/hooks/46-israelos-release.hook" <<'EOF'
# remove from airootfs!
[Trigger]
Operation = Install
Type = Package
Target = filesystem

[Action]
Description = Branding IsraelOS
When = PostTransaction
Exec = /bin/sh -c "rm -f /etc/os-release && printf 'NAME=IsraelOS\nPRETTY_NAME=IsraelOS\nID=israelos\nID_LIKE=arch\n' > /etc/os-release"
EOF

# Keyboard: English + Hebrew, Alt+Shift to switch
cat >"$root/etc/xdg/kxkbrc" <<'EOF'
[Layout]
Use=true
LayoutList=us,il,ara
Options=grp:alt_shift_toggle
ResetOldOptions=true
EOF

cat >"$root/etc/X11/xorg.conf.d/00-keyboard.conf" <<'EOF'
Section "InputClass"
    Identifier "keyboard"
    MatchIsKeyboard "on"
    Option "XkbLayout" "us,il,ara"
    Option "XkbOptions" "grp:alt_shift_toggle"
EndSection
EOF

# Live user with passwordless sudo and autologin
cat >"$root/etc/sysusers.d/live.conf" <<'EOF'
u live 1000 "Live User" /home/live /bin/bash
m live wheel
EOF
echo 'd /home/live 0700 live live -' >"$root/etc/tmpfiles.d/live.conf"
echo 'live ALL=(ALL:ALL) NOPASSWD: ALL' >"$root/etc/sudoers.d/10-live"

cat >"$root/etc/sddm.conf.d/autologin.conf" <<'EOF'
[Autologin]
User=live
Session=plasma
Relogin=true
EOF

# The live user has no password, so never lock the screen
cat >"$root/etc/xdg/kscreenlockerrc" <<'EOF'
[Daemon]
Autolock=false
LockOnResume=false
EOF

# Services: SDDM + NetworkManager instead of releng's networkd/iwd
find "$root/etc/systemd/system" \( -name 'systemd-networkd*' -o -name 'iwd.service' \) -prune -exec rm -rf {} +
ln -sf /usr/lib/systemd/system/sddm.service "$root/etc/systemd/system/display-manager.service"
ln -sf /usr/lib/systemd/system/NetworkManager.service \
  "$root/etc/systemd/system/multi-user.target.wants/NetworkManager.service"

mkarchiso -v -r -w "$here/work" -o "$here/out" "$profile"
