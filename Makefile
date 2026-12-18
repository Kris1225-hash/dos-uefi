.DELETE_ON_ERROR:
.PHONY: all run win
all: build/dos-uefi.img
win: build/dos-win.img

# Use a fixed FAT timestamp and volume serial instead of the build clock.
export SOURCE_DATE_EPOCH := 366422400
export TZ := UTC
PCJS_REV := 90c0263ee5348d2b7a93b89626ec98fd927c8a91
EFI := $(if $(wildcard build/tools/usr/include/efi),build/tools/usr,/usr)/include/efi
NASM := $(or $(wildcard build/tools/usr/bin/nasm),nasm)
FONT ?= /usr/share/consolefonts/Lat15-VGA16.psf.gz
OVMF ?= /usr/share/OVMF/OVMF_CODE_4M.fd
VARS ?= /usr/share/OVMF/OVMF_VARS_4M.fd

build:
	mkdir -p $@

build/PCDOS100.json: | build
	curl -fsSL https://raw.githubusercontent.com/jeffpar/pcjs-diskettes/$(PCJS_REV)/pcx86/sys/dos/ibm/1.00/PCDOS100.json -o $@

build/dos.img: build/PCDOS100.json floppy.py
	python3 floppy.py $< $@

build/font.bin: $(FONT) | build
	gzip -dc $< | dd bs=1 skip=4 count=4096 status=none > $@

target := x86_64-w64-windows-gnu
build/win-loader.obj build/win-real.bin: flags := -DWIN_BOOT
build/loader.obj build/win-loader.obj: loader.c | build
	clang --target=$(target) $(flags) -ffreestanding -fshort-wchar -mno-red-zone -fno-stack-protector -Os -Wall -Wextra -Werror -isystem $(EFI) -isystem $(EFI)/x86_64 -c $< -o $@

build/real.bin build/win-real.bin: real.asm build/font.bin
	$(NASM) $(flags) -Werror -f bin $< -o $@

build/WIN.COM: win.asm | build
	$(NASM) -Werror -f bin $< -o $@
	touch -d @$(SOURCE_DATE_EPOCH) $@

build/win-floppy.img: build/dos.img build/WIN.COM
	cp $< $@
	mcopy -m -i $@ build/WIN.COM ::WIN.COM

build/payload.obj: build/real.bin build/dos.img
build/win-payload.obj: build/win-real.bin build/win-floppy.img
build/payload.obj build/win-payload.obj:
	printf '.section .rdata,"dr"\n.globl payload\npayload: .incbin "%s"\n.incbin "%s"\n' $^ | clang --target=$(target) -x assembler -c -o $@ -

build/BOOTX64.EFI: build/loader.obj build/payload.obj
build/win.EFI: build/win-loader.obj build/win-payload.obj
build/BOOTX64.EFI build/win.EFI:
	lld-link /subsystem:efi_application /entry:efi_main /nodefaultlib /timestamp:0 /out:$@ $^

build/dos-uefi.img: build/BOOTX64.EFI
build/dos-win.img: build/win.EFI
build/dos-uefi.img build/dos-win.img:
	mformat -C -i $@ -T 32768 -N 0x19810812 -v DOSUEFI ::
	mmd -i $@ ::/EFI ::/EFI/BOOT
	mcopy -i $@ $< ::/EFI/BOOT/BOOTX64.EFI

run: build/dos-uefi.img
	qemu-system-x86_64 -machine q35 -m 128 -nic none -no-reboot \
		-drive if=pflash,format=raw,readonly=on,file=$(OVMF) \
		-drive if=pflash,format=raw,snapshot=on,file=$(VARS) \
		-drive if=virtio,format=raw,readonly=on,file=$< $(QEMU_ARGS)
