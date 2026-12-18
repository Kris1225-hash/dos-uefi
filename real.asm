; Q35 + OVMF. DOS uses only the contiguous RAM below the SMM hole.
org 0
%define DOS_KB 192
%define SEGMENT_BASE 0x5000
%define BASE (SEGMENT_BASE << 4)
%define BIOS_SIZE 0x4000
%define DISK (SEGMENT_BASE + BIOS_SIZE / 16)

bits 64
origin: dd 0
stride: dd 0
entry:
%ifdef WIN_BOOT
    ; Retain the x64 ABI's nonvolatile registers on the firmware stack.
    pushfq
    cli
    push rbx
    push rbp
    push rsi
    push rdi
    push r12
    push r13
    push r14
    push r15
    mov [rel saved_sp], rsp
    sgdt [rel saved_gdt]
    sidt [rel saved_idt]
    mov [rel saved_cs], cs
    mov [rel saved_ds], ds
    mov [rel saved_ss], ss
    mov [rel saved_es], es
    mov [rel saved_fs], fs
    mov [rel saved_gs], gs
    mov rax, cr0
    mov [rel saved_cr0], eax
    mov rax, cr3
    mov [rel saved_cr3], eax
    mov rax, cr4
    mov [rel saved_cr4], eax
    ; Block the firmware's local APIC timer (vector 20h = DOS terminate).
    ; The legacy PIC's ExtINT delivery is independent of APIC priority.
    mov rax, cr8
    mov [rel saved_cr8], eax
    mov eax, 15
    mov cr8, rax
    in al, 0x21
    mov [rel saved_pic], al
    in al, 0xa1
    mov [rel saved_pic+1], al
%else
    cli
%endif
    cld
    lgdt [rel gdtr]
    push 8
    lea rax, [rel compat]
    push rax
    retfq

align 8
gdt:
    dq 0
    dq 0x00cf9a000000ffff       ; 08: flat 32-bit code
    dq 0x00cf92000000ffff       ; 10: flat data for the GOP framebuffer
    dq 0x00009a000000ffff | (BASE << 16) ; 18: 16-bit code at BASE
    dq 0x000092000000ffff       ; 20: 16-bit data
%ifdef WIN_BOOT
    dq 0x00af9a000000ffff       ; 28: long-mode return
%endif
gdtr: dw $-gdt-1
      dq BASE+gdt
idtr: dw 0x3ff
      dd 0

bits 32
compat:
    mov eax, cr0
    btr eax, 31                 ; leave paging and long mode
    mov cr0, eax
    mov ecx, 0xc0000080
    rdmsr
    btr eax, 8                  ; EFER.LME
    wrmsr
    xor eax, eax
    mov cr4, eax
    mov ax, 0x10
    mov fs, ax                  ; retain FS's 4 GiB limit in real mode
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov gs, ax
    mov ss, ax
    jmp 0x18:protected16

bits 16
protected16:
    mov eax, cr0
    and eax, 0xfffffffe
    mov cr0, eax
    jmp SEGMENT_BASE:real

%macro vector 2
    mov word [%1 * 4], %2
%endmacro
real:
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7c00
    lidt [cs:idtr]
%ifdef WIN_BOOT
    push cs
    pop es
    xor si, si
    mov di, page_zero
    mov cx, 1024
    rep movsd
    mov es, ax
%endif
    xor di, di
    mov eax, (SEGMENT_BASE << 16) + default_irq
    mov cx, 256
    rep stosd
    xor ax, ax
    mov cx, 128
    rep stosw
    vector 0x08, tick
    vector 0x10, video
    vector 0x11, equipment
    vector 0x12, memory
    vector 0x13, disk
    vector 0x16, keyboard
    vector 0x1a, clock
    vector 0x1e, parameters
    mov word [0x410], 0x21     ; one floppy, 80-column color display
    mov word [0x413], DOS_KB
    mov word [0x41a], 0x1e
    mov word [0x41c], 0x1e
    mov byte [0x449], 3
    mov word [0x44a], 80
    mov word [0x44c], 4096
    mov word [0x463], 0x3d4
    mov byte [0x484], 24

%ifdef WIN_BOOT
    vector 0x60, windows
%endif
    ; Restore the PC interrupt mapping and enable only the 18.2 Hz timer.
    mov al, 0x11
    out 0x20, al
    out 0xa0, al
    mov al, 8
    out 0x21, al
    mov al, 0x70
    out 0xa1, al
    mov al, 4
    out 0x21, al
    mov al, 2
    out 0xa1, al
    mov al, 1
    out 0x21, al
    out 0xa1, al
    mov al, 0xff
    out 0xa1, al
    dec al
    out 0x21, al
    mov al, 0x36
    out 0x43, al
    xor al, al
    out 0x40, al
    out 0x40, al
    ; i8042: translated set 1, polling instead of IRQ1.
    mov al, 0x60
    out 0x64, al
    mov al, 0x64
    out 0x60, al
    mov al, 0xf4
    out 0x60, al

    push cs
    pop ds
    mov si, heading
    xor bx, bx
    mov edx, 0x68f568
.title:
    lodsb
    test al, al
    jz .boot
    push si
    call glyph
    pop si
    inc bx
    jmp .title
.boot:
    ; Advance two rows from the heading to the 80x25 console.
    mov eax, [stride]
    shl eax, 5
    add [origin], eax
    mov ax, DISK
    mov ds, ax
    xor si, si
    mov di, 0x7c00
    mov cx, 256
    rep movsw
    xor ax, ax
    mov ds, ax
    xor dx, dx
    jmp 0:0x7c00

%ifdef WIN_BOOT
heading: db 'UEFI x64  ->  REAL MODE          Type WIN to start Windows          A:  160 KB', 0
saved_sp: dq 0
saved_gdt: times 10 db 0
saved_idt: times 10 db 0
saved_cs: dw 0
saved_ds: dw 0
saved_ss: dw 0
saved_es: dw 0
saved_fs: dw 0
saved_gs: dw 0
saved_cr0: dd 0
saved_cr3: dd 0
saved_cr4: dd 0
saved_cr8: dd 0
page_zero: times 4096 db 0
saved_pic: dw 0

; WIN.COM calls INT 60h. No stack accesses until we're back on OVMF's stack.
windows:
    cli
    cld
    mov ax, cs
    mov ds, ax
    xor ax, ax
    mov es, ax
    mov si, page_zero
    xor di, di
    mov cx, 1024
    rep movsd
    mov al, 0x60
    out 0x64, al
    mov al, 0x65                ; enable keyboard interrupts again
    out 0x60, al
    mov al, [cs:saved_pic+1]
    out 0xa1, al
    mov al, [cs:saved_pic]
    out 0x21, al
    lgdt [cs:gdtr]
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp dword 8:BASE+resume32

bits 32
resume32:
    mov ax, 0x10
    mov ds, ax
    mov eax, [BASE+saved_cr4]
    mov cr4, eax
    mov eax, [BASE+saved_cr3]
    mov cr3, eax
    mov ecx, 0xc0000080
    rdmsr
    bts eax, 8
    wrmsr
    mov eax, [BASE+saved_cr0]
    mov cr0, eax
    jmp 0x28:BASE+resume64

bits 64
resume64:
    lgdt [rel saved_gdt]
    lidt [rel saved_idt]
    mov ss, [rel saved_ss]
    mov rsp, [rel saved_sp]
    mov ds, [rel saved_ds]
    mov es, [rel saved_es]
    mov fs, [rel saved_fs]
    mov gs, [rel saved_gs]
    movzx eax, word [rel saved_cs]
    push rax
    lea rax, [rel firmware]
    push rax
    retfq
firmware:
    mov eax, [rel saved_cr8]
    mov cr8, rax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rdi
    pop rsi
    pop rbp
    pop rbx
    popfq
    ret
bits 16
%else
heading: db 'UEFI x64  ->  REAL MODE', '                               ', 'A:  160 KB  /  RAM FLOPPY', 0
%endif
default_irq:
    iret
equipment:
    mov ax, 0x21
    iret
memory:
    mov ax, DOS_KB
    iret

tick:
    push ax
    push ds
    xor ax, ax
    mov ds, ax
    inc dword [0x46c]
    cmp dword [0x46c], 0x1800b0
    jb .send
    mov dword [0x46c], 0
    mov byte [0x470], 1
.send:
    mov al, 0x20
    out 0x20, al
    pop ds
    pop ax
    iret
clock:
    push ds
    push word 0
    pop ds
    test ah, ah
    jnz .set
    mov cx, [0x46e]
    mov dx, [0x46c]
    xor ax, ax
    xchg al, [0x470]
    pop ds
    iret
.set:
    mov [0x46e], cx
    mov [0x46c], dx
    pop ds
    iret

; Single-sided 40x8, 512-byte sectors. Writes affect only the RAM copy.
parameters: db 0xdf, 2, 0x25, 2, 8, 0x2a, 0xff, 0x50, 0xf6, 15, 8
disk:
    push bp
    mov bp, sp
    test ah, ah
    jz .ok
    cmp ah, 2
    je .transfer
    cmp ah, 3
    jne .error
.transfer:
    test dx, dx
    jnz .error
    cmp ch, 40
    jae .error
    cmp cl, 1
    jb .error
    cmp cl, 8
    ja .error
    test al, al
    jz .error
    push ds
    push es
    pusha
    cld
    movzx si, ch
    shl si, 3
    xor ch, ch
    dec cx
    add si, cx
    movzx cx, al
    mov di, si
    add di, cx
    cmp di, 320
    ja .range
    shl si, 5
    add si, DISK
    shl cx, 8
    mov di, bx
    cmp ah, 3
    je .write
    mov ds, si
    xor si, si
    jmp .copy
.write:
    push es
    pop ds
    mov es, si
    mov si, bx
    xor di, di
.copy:
    rep movsw
    popa
    pop es
    pop ds
.ok:
    xor ah, ah
    and byte [bp+6], 0xfe
    pop bp
    iret
.range:
    popa
    pop es
    pop ds
.error:
    mov ax, 0x0400
    or byte [bp+6], 1
    pop bp
    iret

; INT 16h: nonblocking peek (ZF), blocking read and modifier state.
keyboard:
    push bp
    mov bp, sp
    push ax                     ; function number at SS:BP-1
    push bx
    push ds
    push cs
    pop ds
    cmp ah, 2
    je .flags
    sti
.poll:
    cmp word [pending], 0
    jne .ready
    in al, 0x64
    test al, 1
    jz .empty
    in al, 0x60
    mov ah, al
    and al, 0x7f
    cmp al, 0x2a
    je .shift
    cmp al, 0x36
    je .shift
    cmp al, 0x1d
    je .ctrl
    cmp ah, 0x3a
    je .caps
    cmp ah, 0x39
    ja .poll
    movzx bx, ah
    mov al, [plain+bx]
    test byte [mods], 2
    jz .case
    mov al, [shifted+bx]
.case:
    mov bx, ax
    or bl, 0x20
    cmp bl, 'a'
    jb .store
    cmp bl, 'z'
    ja .store
    test byte [mods], 0x40
    jz .control
    xor al, 0x20
.control:
    test byte [mods], 4
    jz .store
    and al, 0x1f
.store:
    test al, al
    jz .poll
    mov [pending], ax
    jmp .ready
.shift:
    mov al, 2
    jmp .modifier
.ctrl:
    mov al, 4
.modifier:
    test ah, 0x80
    jnz .release
    or [mods], al
    jmp .poll
.release:
    not al
    and [mods], al
    jmp .poll
.caps:
    xor byte [mods], 0x40
    jmp .poll
.empty:
    test byte [bp-1], 1
    jnz .none
    hlt                         ; IRQ0 wakes us at most 55 ms later
    jmp .poll
.none:
    or byte [bp+6], 0x40
    jmp .done
.ready:
    mov ax, [pending]
    and byte [bp+6], 0xbf
    test byte [bp-1], 1
    jnz .done
    mov word [pending], 0
    jmp .done
.flags:
    mov al, [mods]
.done:
    pop ds
    pop bx
    mov sp, bp
    pop bp
    iret
pending: dw 0
mods: db 0
plain:   db 0,27,'1234567890-=',8,9,'qwertyuiop[]',13,0,"asdfghjkl;'`",0,92,'zxcvbnm,./',0,'*',0,' '
shifted: db 0,27,'!@#$%^&*()_+',8,9,'QWERTYUIOP{}',13,0,'ASDFGHJKL:',34,'~',0,'|','ZXCVBNM<>?',0,'*',0,' '

; INT 10h teletype. Mirror the actual characters to QEMU's debug console.
video:
    cmp ah, 0x0f
    je .mode
    cmp ah, 3
    je .position
    cmp ah, 0x0e
    jne .return
    out 0xe9, al
    pushad
    push ds
    push es
    push cs
    pop ds
    push cs
    pop es
    cld
    mov bx, [cursor]
    push ax
    mov al, [cells+bx]
    call put
    pop ax
    cmp al, 13
    je .cr
    cmp al, 10
    je .lf
    cmp al, 8
    je .bs
    cmp al, 7
    je .show
    mov [cells+bx], al
    call put
    inc bx
    jmp .check
.cr:
    mov ax, bx
    mov dl, 80
    div dl
    mul dl
    mov bx, ax
    jmp .show
.bs:
    test bx, bx
    jz .show
    dec bx
    jmp .show
.lf:
    add bx, 80
.check:
    cmp bx, 2000
    jb .show
    sub bx, 80
    push bx
    mov si, cells+80
    mov di, cells
    mov cx, 1920
    rep movsb
    mov al, ' '
    mov cx, 80
    rep stosb
    xor bx, bx
.redraw:
    mov al, [cells+bx]
    call put
    inc bx
    cmp bx, 2000
    jb .redraw
    pop bx
.show:
    mov [cursor], bx
    mov al, '_'
    call put
    pop es
    pop ds
    popad
.return:
    iret
.mode:
    mov ax, 0x5003
    xor bh, bh
    iret
.position:
    push ax
    mov ax, [cs:cursor]
    mov dl, 80
    div dl
    xchg al, ah
    mov dx, ax
    mov cx, 0x0607
    pop ax
    iret

put:
    mov edx, 0xd8e8d8
; AL = character, BX = cell index, EDX = RGB. FS spans physical memory.
glyph:
    movzx si, al
    shl si, 4
    add si, font
    mov ax, bx
    mov cl, 80
    div cl
    movzx edi, al
    shl edi, 4
    imul edi, [stride]
    add edi, [origin]
    movzx eax, ah
    shl eax, 5
    add edi, eax
    mov ch, 16
.row:
    lodsb
    mov cl, 8
.pixel:
    shl al, 1
    sbb ebp, ebp
    and ebp, edx
    mov [fs:edi], ebp
    add edi, 4
    dec cl
    jnz .pixel
    sub edi, 32
    add edi, [stride]
    dec ch
    jnz .row
    ret

cursor: dw 0
cells: times 2000 db ' '
font: incbin 'build/font.bin'
times BIOS_SIZE-($-$$) db 0
