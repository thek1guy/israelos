# IsraelOS
Experimental Arch-based distro with KDE Plasma.

Build: `sudo ./build.sh` on Arch (needs wallpaper.png).

- Google Chrome is downloaded from Google on first boot of an installed system.
- KDE usage statistics are ON at the detailed level by default. Turn them off in System Settings.
- The installer is experimental. Try it in a VM first.

## Using the release files
    cat israelos.iso.part-* > israelos.iso
    sha256sum -c SHA256SUMS
