/* SPDX-License-Identifier: GPL-3.0-only */
/* The vertical headings ("Bundesliga" beside the tables) at every colour depth.
 *
 * The game writes a heading horizontally into a bitmap and turns it by a quarter with two functions
 * (0x5eb270 and 0x5eb3b0 in anstoss2.exe of the CD): GetBitmapBits, the pixels moved one by one,
 * SetBitmapBits. Both move 16-bit pixels and give up unless both bitmaps have 15 or 16 bits per pixel,
 * leaving the turned bitmap as it was created: black. Windows 98 in 16-bit colour passes; current Windows
 * and Wine, whose bitmaps have 32 bits per pixel, get a black bar in place of the heading.
 *
 * This is both functions written anew in their own bytes, for any depth of whole bytes per pixel and with
 * each bitmap's own bytes per row:
 *
 * - left  (0x5eb270, cdecl (CBitmap *from, CBitmap *to)): the pixel at row y, column x goes to row w-1-x,
 *   column y (a quarter to the left); w and h are from's width and height.
 * - right (0x5eb3b0, the same arguments): the pixel at row y, column x goes to row x, column h-1-y.
 *
 * As before, 0 if the bitmaps don't fit each other (now also when to isn't from turned), else 1. src/a2patch.py
 * --headings fills the table at the end with the build's addresses. Assembled by src/a2v101build.py into
 * src/a2rotate.json.
 */
.intel_syntax noprefix
.code32
.text
.globl _start
_start:

/* locals: from's BITMAP, to's BITMAP, then */
.equ FROM, 0x00
.equ TO, 0x18
.equ ROW_STEP, 0x30                     /* the direction, then what a row of from moves the start in to */
.equ FROM_BITS, 0x34
.equ TO_BITS, 0x38
.equ PIXEL, 0x3c                        /* bytes per pixel */
.equ START, 0x40                        /* where the current row of from starts in to */
.equ ROWS, 0x44                         /* rows of from left */
.equ LOCALS, 0x48
.equ ARG_FROM, LOCALS + 0x14            /* behind the locals, four pushes and the return address */
.equ ARG_TO, LOCALS + 0x18
/* BITMAP */
.equ WIDTH, 4
.equ HEIGHT, 8
.equ ROW_BYTES, 0xc
.equ BITS_PIXEL, 0x12

.globl left
left:
    xor eax, eax
turn:
    push ebp
    push ebx
    push esi
    push edi
    sub esp, LOCALS
    mov [esp+ROW_STEP], eax
    lea eax, [esp+FROM]
    push eax
    push 0x18
    mov eax, [esp+ARG_FROM+8]
    push dword ptr [eax+4]
    mov eax, [get_object]
    call [eax]                          /* GetObjectA(from, sizeof(BITMAP), &from's) */
    lea eax, [esp+TO]
    push eax
    push 0x18
    mov eax, [esp+ARG_TO+8]
    push dword ptr [eax+4]
    mov eax, [get_object]
    call [eax]
    movzx eax, word ptr [esp+FROM+BITS_PIXEL]
    cmp ax, [esp+TO+BITS_PIXEL]
    jne .fail
    cmp eax, 8
    jb .fail
    add eax, 7
    shr eax, 3
    mov [esp+PIXEL], eax
    mov eax, [esp+FROM+WIDTH]
    test eax, eax
    jle .fail
    cmp eax, [esp+TO+HEIGHT]
    jne .fail
    mov eax, [esp+FROM+HEIGHT]
    test eax, eax
    jle .fail
    cmp eax, [esp+TO+WIDTH]
    jne .fail
    mov esi, [esp+FROM+HEIGHT]
    imul esi, [esp+FROM+ROW_BYTES]      /* from's size */
    push esi
    call [new]
    add esp, 4
    test eax, eax
    jz .ok
    mov [esp+FROM_BITS], eax
    push eax
    push esi
    mov eax, [esp+ARG_FROM+8]
    push dword ptr [eax+4]
    mov eax, [get_bitmap_bits]
    call [eax]
    cmp eax, esi
    jne .free_from
    mov eax, [esp+TO+HEIGHT]
    imul eax, [esp+TO+ROW_BYTES]
    push eax
    call [new]
    add esp, 4
    test eax, eax
    jz .free_from
    mov [esp+TO_BITS], eax
    jmp copy

/* right's place in the game, in the middle of left's code */
.org 0x140, 0xcc
.globl right
right:
    xor eax, eax
    inc eax
    jmp turn

copy:
    mov eax, [esp+TO_BITS]
    mov edx, [esp+PIXEL]
    mov ebp, [esp+TO+ROW_BYTES]         /* what a pixel of from moves to: a row of to */
    cmp dword ptr [esp+ROW_STEP], 0
    jne 1f
    mov ecx, [esp+FROM+WIDTH]           /* left: from row w-1, a pixel further to the right per row, */
    dec ecx                             /* a row up per pixel */
    imul ecx, ebp
    add eax, ecx
    neg ebp
    jmp 2f
1:  mov ecx, [esp+FROM+HEIGHT]          /* right: from column h-1, a pixel further to the left per row, */
    dec ecx                             /* a row down per pixel */
    imul ecx, edx
    add eax, ecx
    neg edx
2:  mov [esp+START], eax
    mov [esp+ROW_STEP], edx
    mov eax, [esp+FROM+HEIGHT]
    mov [esp+ROWS], eax
    mov ebx, [esp+FROM_BITS]
.row:
    mov esi, ebx
    mov edi, [esp+START]
    mov edx, [esp+FROM+WIDTH]
.pixel:
    mov ecx, [esp+PIXEL]
    rep movsb
    sub edi, [esp+PIXEL]
    add edi, ebp
    dec edx
    jnz .pixel
    add ebx, [esp+FROM+ROW_BYTES]
    mov eax, [esp+ROW_STEP]
    add [esp+START], eax
    dec dword ptr [esp+ROWS]
    jnz .row
    push dword ptr [esp+TO_BITS]
    mov eax, [esp+TO+HEIGHT+4]
    imul eax, [esp+TO+ROW_BYTES+4]
    push eax
    mov eax, [esp+ARG_TO+8]
    push dword ptr [eax+4]
    mov eax, [set_bitmap_bits]
    call [eax]                          /* SetBitmapBits(to, size, bits) */
    push dword ptr [esp+TO_BITS]
    call [delete]
    add esp, 4
.free_from:
    push dword ptr [esp+FROM_BITS]
    call [delete]
    add esp, 4
.ok:
    mov eax, 1
    jmp .out
.fail:
    xor eax, eax
.out:
    add esp, LOCALS
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret

/* The game's addresses, filled in by a2patch.py; the three imports as their import address table entries. */
.balign 4
.globl table
table:
get_object:      .long 0
get_bitmap_bits: .long 0
set_bitmap_bits: .long 0
new:             .long 0
delete:          .long 0
.globl end
end:
