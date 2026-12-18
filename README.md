# DOS / UEFI

Boot **IBM PC DOS 1.00 (1981)** from x64 UEFI. Type `WIN` at the real `A>` prompt to launch **Windows 11** without a reset. Restart Windows to get back to DOS. No CSMWrap, no SeaBIOS, no DOSBox.

[![OVMF boots PC DOS 1.00, WIN launches Windows 11 Pro 25H2, and a Windows restart returns to DOS.](win.webp)](https://github.com/Kris1225-hash/dos-uefi/releases/download/v0.2.0/dos-win-demo.mp4)

[Watch with sound (MP4, 24 seconds)](https://github.com/Kris1225-hash/dos-uefi/releases/download/v0.2.0/dos-win-demo.mp4) · Edited from QEMU console captures, with pauses and close-ups for readability.

Choose [standalone DOS](#try-it) for the original 40-file disk or [DOS + Windows](#optional-type-win-to-boot-windows-11) for the round trip. Both use the original IBM boot sector.

## Try it

Use a disposable **x86-64 QEMU VM with OVMF and Secure Boot off**. This is a Q35 experiment, not a bootloader for physical machines. It takes over low memory, the interrupt controllers and the PS/2 keyboard controller.

On an x86-64 Debian 13 host with a graphical desktop:

```sh
sudo apt install git make clang lld nasm gnu-efi console-setup-linux mtools curl python3 qemu-system-x86 qemu-system-gui ovmf
git clone https://github.com/Kris1225-hash/dos-uefi.git
cd dos-uefi
make run
```

The build downloads a [pinned PCjs disk image](https://github.com/jeffpar/pcjs-diskettes/blob/90c0263ee5348d2b7a93b89626ec98fd927c8a91/pcx86/sys/dos/ibm/1.00/PCDOS100.json). Only use it if you have the right to use the software. [The converter](floppy.py) restores the bytes PCjs replaced with a synthetic FAT parameter block, then checks the SHA-256 of the **entire 163,840-byte floppy** before embedding it.

At the date prompt, type `8-12-81` and press Enter. Then try:

```dos
DIR *.COM
CHKDSK
```

`CHKDSK` should report 40 files and 196,608 bytes of total memory. `A:` is a writable RAM copy. **Resetting the VM discards changes.**

For Proxmox, run `make` and import `build/dos-uefi.img` as the only boot drive on a Q35 VM. Use OVMF, a 4 MiB EFI variables disk without pre-enrolled keys, VirtIO block, standard VGA and 256 MiB RAM. No network or floppy controller is needed.

## Optional: type WIN to boot Windows 11

> [!WARNING]
> Use a disposable clone, not your everyday Windows installation. Changing firmware settings can trigger BitLocker recovery. Real-mode code can overwrite firmware memory. Run only trusted DOS programs.

1. Install the same build dependencies as above. In the repository, run `make win` **instead of** `make run`. This builds `build/dos-win.img`, not a Windows installer.
2. Create a Q35/OVMF VM with Secure Boot off, standard VGA, a PS/2 keyboard and 6 GiB of RAM. Attach `build/dos-win.img` as VirtIO block and your own UEFI-installed Windows 11 disk as SATA.
3. Set the firmware boot order to **VirtIO first, SATA second**. On Proxmox use a 4 MiB EFI variables disk without pre-enrolled keys. Leave both drives enabled in the boot order.

Enter `8-12-81` at the date prompt, then type `WIN` at `A>`. Restart Windows normally to return to DOS. Any changes to `A:` are lost when you leave DOS. The Windows disk is not exposed through DOS disk services.

Tested on Proxmox/KVM with Windows 11 Pro 25H2 (build 26200.6584). QEMU reported no reset on the way to Windows. After the Windows restart, `CHKDSK` reported 41 files on `A:`.

### How WIN gets back to UEFI

`make win` adds [WIN.COM](win.asm) to a copy of the floppy. Its **38 bytes** print a message and call `INT 60h`. The mode switch is in the [loader's interrupt handler](real.asm), not those 38 bytes.

Unlike the standalone build, this variant **does not call `ExitBootServices()` before DOS**. It reserves conventional memory, saves page zero and the firmware CPU context, then enters real mode. `INT 60h` restores page zero, paging, long mode and the firmware stack. Back in x64 mode, the [EFI application](loader.c) uses `LoadImage()` and `StartImage()` to launch `\EFI\Microsoft\Boot\bootmgfw.efi` from the Windows EFI system partition. DOS does not stay resident.

## Standalone demo

[![OVMF starts DOS, the IBM version banner appears, and DIR and CHKDSK run at the A prompt.](demo.webp)](https://github.com/Kris1225-hash/dos-uefi/releases/download/v0.1.0/dos-uefi-demo.mp4)

[Watch the original demo with sound (MP4, 24 seconds)](https://github.com/Kris1225-hash/dos-uefi/releases/download/v0.1.0/dos-uefi-demo.mp4) · CPU snapshots from the QEMU monitor.

## How does DOS get BIOS services without CSMWrap?

1. **UEFI.** OVMF loads `EFI/BOOT/BOOTX64.EFI` from a FAT disk. [The x64 loader](loader.c) finds the graphics framebuffer, places 16 KiB of low-memory code and data at `0x50000` with the floppy immediately after it, and calls `ExitBootServices()`.
2. **CPU transition.** [The assembly entry point](real.asm) loads a private descriptor table, enters 32-bit compatibility mode, disables paging and long mode, then steps through 16-bit protected mode into real mode. It keeps a flat `FS` segment so 16-bit code can still draw to the framebuffer.
3. **PC services.** Instead of loading a Compatibility Support Module, the project installs its own small set of interrupt handlers. `INT 10h` draws text, `INT 13h` reads and writes the RAM floppy, `INT 16h` polls the keyboard, and `INT 1Ah` provides timer ticks. DOS sees the contiguous 192 KiB below OVMF's SMM reservation.
4. **1981.** The loader copies sector one to `0000:7C00` and jumps there. IBM's original code loads `IBMBIO.COM`, `IBMDOS.COM` and `COMMAND.COM`. No EFI service calls are needed after the handoff.

This is **not a complete PC BIOS**. It expects an i8042 keyboard, a 32-bit linear GOP framebuffer below 4 GiB, and the Q35/OVMF low-memory layout. Programs that need ROM BASIC, direct text-mode video memory or other BIOS functions may not work.

## License and credits

[MIT](LICENSE) covers this project's source. No IBM or Microsoft operating system binaries are included in the repository or release. Keep the generated EFI applications and disk images private: they embed DOS and a console font.

Disk preservation and [the original boot sector listing](https://www.pcjs.org/software/pcx86/sys/dos/ibm/1.00/debugger/#pc-dos-100-boot-sector) courtesy of PCjs. For the other direction, see [Windows ntX](https://github.com/Kris1225-hash/windows-ntx): Windows 10 and 11 from MS-DOS.
