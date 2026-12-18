#include <efi.h>

// Leave the OVMF SMM hole at 0x30000..0x4ffff alone. Fit the services
// and RAM floppy below the firmware's boot-services page at 0x87000.
#define BASE 0x50000
#define SIZE (0x4000 + 160 * 1024)
extern const UINT8 payload[SIZE];
struct display {
    UINT32 origin;
    UINT32 stride;
};

static EFI_STATUS setup_display(EFI_BOOT_SERVICES *bs, struct display *screen) {
    EFI_GUID guid = EFI_GRAPHICS_OUTPUT_PROTOCOL_GUID;
    EFI_GRAPHICS_OUTPUT_PROTOCOL *gop;
    EFI_STATUS status = bs->LocateProtocol(&guid, NULL, (VOID **)&gop);
    if (EFI_ERROR(status)) return status;

    // Prefer a legible 8x16 font at 800x600, otherwise keep the firmware mode.
    for (UINT32 i = 0; i < gop->Mode->MaxMode; i++) {
        EFI_GRAPHICS_OUTPUT_MODE_INFORMATION *info;
        UINTN size;
        if (EFI_ERROR(gop->QueryMode(gop, i, &size, &info))) continue;
        int match = info->HorizontalResolution == 800 && info->VerticalResolution == 600;
        bs->FreePool(info);
        if (match && !EFI_ERROR(gop->SetMode(gop, i))) break;
    }
    EFI_GRAPHICS_OUTPUT_MODE_INFORMATION *info = gop->Mode->Info;
    UINT32 w = info->HorizontalResolution, h = info->VerticalResolution;
    // FS has a flat 32-bit limit after the transition. Both RGB orders work
    // because the console uses equal red and blue channel values.
    if (w < 640 || h < 432 || info->PixelFormat > PixelBlueGreenRedReserved8BitPerColor ||
        gop->Mode->FrameBufferBase + gop->Mode->FrameBufferSize > (1ULL << 32))
        return EFI_UNSUPPORTED;
    screen->stride = 4 * info->PixelsPerScanLine;
    screen->origin = gop->Mode->FrameBufferBase + (h - 432) / 2 * screen->stride + (w - 640) / 2 * 4;
    EFI_GRAPHICS_OUTPUT_BLT_PIXEL black = {0};
    return gop->Blt(gop, &black, EfiBltVideoFill, 0, 0, 0, 0, w, h, 0);
}

EFI_STATUS EFIAPI efi_main(EFI_HANDLE image, EFI_SYSTEM_TABLE *st) {
    EFI_BOOT_SERVICES *bs = st->BootServices;
    EFI_PHYSICAL_ADDRESS address = BASE;
    EFI_STATUS status = bs->AllocatePages(AllocateAddress, EfiLoaderCode, SIZE / 4096, &address);
    if (EFI_ERROR(status)) {
        st->ConOut->OutputString(st->ConOut, L"DOS: low memory unavailable\r\n");
        return status;
    }
    bs->CopyMem((VOID *)BASE, (VOID *)payload, SIZE);
    status = setup_display(bs, (struct display *)BASE);
    if (EFI_ERROR(status)) {
        st->ConOut->OutputString(st->ConOut, L"DOS: need a 32-bit linear GOP framebuffer below 4 GiB\r\n");
        bs->FreePages(address, SIZE / 4096);
        return status;
    }

    static EFI_MEMORY_DESCRIPTOR map[2048];
    UINTN key, desc_size;
    UINT32 version;
    do {
        UINTN size = sizeof map;
        status = bs->GetMemoryMap(&size, map, &key, &desc_size, &version);
        if (EFI_ERROR(status)) return status;
        status = bs->ExitBootServices(image, key);
    } while (status == EFI_INVALID_PARAMETER);
    if (EFI_ERROR(status)) return status;
    ((void (*)(void))(BASE + sizeof(struct display)))();
    __builtin_unreachable();
}
