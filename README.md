# IsraelOS
Experimental Arch-based distro with KDE Plasma.

## Download and put the ISO together
The ISO is split in two because GitHub limits file size.

1. From [Releases](https://github.com/thek1guy/israelos/releases/latest), download all three files into the same folder:
   `israelos.iso.part-aa`, `israelos.iso.part-ab` and `SHA256SUMS`.
2. Join and check them.

**Linux**

    cat israelos.iso.part-aa israelos.iso.part-ab > israelos.iso
    sha256sum -c SHA256SUMS

**macOS**

    cat israelos.iso.part-aa israelos.iso.part-ab > israelos.iso
    shasum -a 256 -c SHA256SUMS

**Windows** (Command Prompt, not PowerShell)

    copy /b israelos.iso.part-aa+israelos.iso.part-ab israelos.iso
    certutil -hashfile israelos.iso SHA256

On Windows, compare the printed hash with the one in `SHA256SUMS`.

3. Try `israelos.iso` in a VM, or write it to a USB stick.

## Build it yourself
`sudo ./build.sh` on Arch (needs wallpaper.png).

## Good to know
- Google Chrome is downloaded from Google on first boot of an installed system.
- KDE usage statistics are ON at the detailed level by default. Turn them off in System Settings.
- The installer has only been tested in a BIOS-mode VM. UEFI, dual boot and real hardware are untested, so back up your data first.
