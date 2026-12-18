; PC DOS 1.00 loads this into the transient program area at offset 100h.
bits 16
org 0x100
    mov dx, message
    mov ah, 9
    int 0x21
    int 0x60                    ; private return to the suspended EFI application
    int 0x20
message: db 'Returning to x64 UEFI...', 13, 10, '$'
