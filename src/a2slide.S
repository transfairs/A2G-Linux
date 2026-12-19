/* SPDX-License-Identifier: GPL-3.0-only */
/* Tables and results slide in row by row, as in "ANSTOSS 2: Verlängerung!" (verl.exe of the 1999 CD).
 *
 * The game's table window (header bitmap, up to 40 rows with a bitmap, a colour strip and cells each)
 * has everything for the effect in all three builds of Anstoss 2 Gold: the fields, the thread that posts
 * a registered message every 10 ms (0x5e9570 in anstoss2.exe of the CD), its handler (0x5e95e0), which
 * draws one frame through a CClientDC, and the speeds the setup gives the header (+e04) and the rows
 * (+acc). Only two pieces are gone: the frame is a "ret 4" (0x5e9af0) and the setup (0x5e9650) draws the
 * table at once (0x5e9b00) instead of starting the thread. This is verl.exe's frame (0x5d24c0) and its
 * start (0x5d2410), written anew from what they do:
 *
 * - The header rises from its bottom edge, the rows glide in from their right edge to the left (each
 *   shows more of its bitmap from its left end), one row 50 ms after the one above. Each moves by
 *   distance * sin(progress * pi/2), with progress = elapsed 10 ms * its speed, up to 1.
 * - Each frame blits the bitmaps that moved from the memory DC (+29c) to the window, with the row's
 *   colour strip and its cells (0x5eada0 with a value, else 0x5e9c90) on top.
 * - Once everything has arrived in one frame, it marks the header and rows as shown, ends the thread
 *   and lets the paint function (0x5e9240) compose the table into the window's buffer.
 *
 * src/a2patch.py --slide puts the code into a function of the game nothing refers to (0x60d000 in
 * anstoss2.exe of the CD, 0x611b90 in run.exe) and fills the table at its end with the build's
 * addresses; the "ret 4" jumps to frame, the setup to start. Assembled by src/a2v101build.py into
 * src/a2slide.json.
 */
.intel_syntax noprefix
.code32
.text
.globl _start
_start:

.equ DC, 0x28                           /* frame's argument (CDC*): behind 0x14 locals and 4 pushes */

/* frame(CDC *dc), thiscall, ret 4: one step of the animation (verl.exe 0x5d24c0) */
.globl frame
frame:
    push ebx
    push ebp
    push esi
    push edi
    mov esi, ecx
    sub esp, 0x14                       /* [esp] the header's rect, [esp+0x10] what arrived */
    xor eax, eax
    mov [esp+0x10], eax
    cmp [esi+0x44], eax                 /* animating? */
    jne 1f
    mov dword ptr [esi+0x4c], 1         /* no: let the thread end */
    jmp .out
1:  mov eax, [time_get_time]
    call [eax]
    xor edx, edx
    mov ecx, 10
    div ecx                             /* in 10 ms */
    cmp dword ptr [esi+0x23c], 0
    jne 2f
    mov dword ptr [esi+0x23c], 1        /* first frame: the start */
    mov [esi+0x240], eax
    and dword ptr [esi+0x244], 0
2:  sub eax, [esi+0x240]
    cmp eax, [esi+0x244]
    je .check                           /* no time passed */
    mov [esi+0x244], eax
    cmp dword ptr [esi+0xdfc], 1        /* a header that isn't shown yet? */
    jne .rows
    cmp dword ptr [esi+0xe00], 0
    jne .rows
    push eax
    fild dword ptr [esp]
    pop eax
    fmul dword ptr [esi+0xe04]
    mov ebp, [esi+0xe14]                /* its height */
    call .slide
    mov ebx, esp
    mov ecx, [esi+0xe08]
    mov [ebx], ecx                      /* left */
    add ecx, [esi+0xe0c]
    mov [ebx+8], ecx                    /* right */
    mov ecx, [esi+0xe10]
    add ecx, ebp
    mov [ebx+12], ecx                   /* bottom */
    dec ecx
    sub ecx, eax
    mov [ebx+4], ecx                    /* top: bottom - 1 - distance so far */
    lea eax, [esi+0xdf4]
    call .blit
    push ebx
    lea eax, [esi+0x22c]
    push eax
    mov eax, [copy_rect]
    call [eax]                          /* the header's rect for the paint function */
.rows:
    xor edi, edi
.row:
    cmp edi, [esi+0xe1c]
    jge .check
    cmp dword ptr [esi+edi*4+0x98c], 1  /* a row to show */
    jne .next
    cmp dword ptr [esi+edi*4+0xa2c], 0  /* not shown yet */
    jne .next
    lea eax, [edi+edi*4+5]              /* 50 ms after the row above */
    neg eax
    add eax, [esi+0x244]
    jle .next
    push eax
    fild dword ptr [esp]
    pop eax
    fmul dword ptr [esi+edi*4+0xacc]
    mov ebp, [esi+edi*4+0xc0c]          /* its width */
    call .slide
    mov ecx, [esi+edi*4+0xb6c]          /* its x */
    lea edx, [ecx+ebp-1]
    sub edx, eax                        /* left: x + width - 1 - distance so far */
    mov ebx, edi
    shl ebx, 4
    lea ebx, [esi+ebx+0x70c]            /* the row's rect */
    cmp [ebx], edx
    je .next
    mov [ebx], edx
    add ecx, ebp
    mov [ebx+8], ecx                    /* right: x + width */
    mov ecx, [esi+edi*4+0xcac]
    mov [ebx+4], ecx                    /* top */
    add ecx, [esi+edi*4+0xd4c]
    mov [ebx+12], ecx                   /* bottom: top + height */
    lea eax, [esi+edi*8+0x5cc]
    call .blit
    mov eax, [esi+edi*4+0x43c]          /* the colour strip, 20 pixels wide */
    cmp eax, 0xff000000
    je 3f
    push eax
    mov eax, [ebx+12]
    sub eax, [ebx+4]
    push eax
    push 0x14
    push dword ptr [ebx+4]
    push dword ptr [ebx]
    mov ecx, [esp+DC+0x14]
    call [fill_solid_rect]              /* CDC::FillSolidRect(x, y, cx, cy, colour) */
3:  push 0                              /* the cells */
    mov ecx, [esp+DC+4]
    cmp dword ptr [esi+edi*4+0xfd0], 0
    je 4f
    push dword ptr [esi+edi*4+0xe40]
    jmp 5f
4:  cmp dword ptr [esi+0xe3c], 0
    je 6f
    push dword ptr [esi+0xe38]
5:  push ecx
    push edi
    mov ecx, esi
    call [draw_cells]                   /* (row, dc, value, 0) */
    jmp .next
6:  push ecx
    push edi
    mov ecx, esi
    call [draw_row]                     /* (row, dc, 0) */
.next:
    inc edi
    jmp .row
.check:                                 /* all there in this frame: the end */
    mov eax, [esi+0xe1c]
    cmp dword ptr [esi+0xdfc], 1
    jne 7f
    inc eax
7:  cmp [esp+0x10], eax
    jne .out
    cmp dword ptr [esi+0xdfc], 1
    jne 8f
    mov dword ptr [esi+0xe00], 1        /* header shown */
8:  xor eax, eax
9:  cmp eax, [esi+0xe1c]
    jge 10f
    mov dword ptr [esi+eax*4+0xa2c], 1  /* rows shown */
    inc eax
    jmp 9b
10: xor eax, eax
    mov [esi+0x44], eax
    inc eax
    mov [esi+0x4c], eax                 /* the thread ends */
    mov [esi+0x224], eax                /* the paint function composes the buffer */
    push dword ptr [esp+DC]
    mov ecx, esi
    call [paint]
.out:
    add esp, 0x14
    pop edi
    pop esi
    pop ebp
    pop ebx
    ret 4

/* st0 = progress, ebp = distance: eax = distance * sin(min(progress, 1) * pi/2); counts a progress of 1
 * as arrived */
.slide:
    fld1
    fcomp st(1)
    fnstsw ax
    sahf
    ja 11f
    fstp st(0)
    fld1
    inc dword ptr [esp+0x14]
11: push ebp
    push 0x3f000000                     /* 0.5 */
    fldpi
    fmul dword ptr [esp]
    fmulp st(1), st
    fsin
    fimul dword ptr [esp+4]
    add esp, 8
    jmp [ftol]

/* eax = CBitmap *, ebx = rect: the bitmap through the memory DC to the rect of frame's DC, from its top
 * left corner */
.blit:
    push dword ptr [eax+4]
    push dword ptr [esi+0x2a0]
    call [select_object]                /* CDC::SelectGdiObject(hdc, object), stdcall */
    push eax
    push 0xcc0020                       /* SRCCOPY */
    push 0
    push 0
    push dword ptr [esi+0x2a0]
    mov eax, [ebx+12]
    sub eax, [ebx+4]
    push eax
    mov eax, [ebx+8]
    sub eax, [ebx]
    push eax
    push dword ptr [ebx+4]
    push dword ptr [ebx]
    mov eax, [esp+DC+8+0x20]
    push dword ptr [eax+4]
    mov eax, [bit_blt]
    call [eax]
    pop eax
    test eax, eax
    jz 12f
    mov eax, [eax+4]
12: push eax
    push dword ptr [esi+0x2a0]
    call [select_object]
    ret

/* From the setup's end (esi = the table, its frame as there), in place of drawing the table at once: wait
 * the setup's argument, end a thread still running, start a new one (verl.exe 0x5d2410). */
.globl start
start:
    push dword ptr [esp+0x58]
    mov eax, [sleep]
    call [eax]
    mov ecx, esi
    call [end_thread]
    xor eax, eax
    push eax                            /* no security attributes, no flags, the default stack, */
    push eax                            /* normal priority */
    push eax
    push eax
    mov [esi+0x4c], eax
    mov [esi+0x208], eax
    push esi
    mov dword ptr [esi+0x44], 1
    push dword ptr [thread]
    call [begin_thread]                 /* AfxBeginThread(thread, this, ...), stdcall */
    mov [esi+0x3c], eax
    and dword ptr [eax+0x24], 0         /* m_bAutoDelete: end_thread deletes it */
    jmp [back]

/* The game's addresses, filled in by a2patch.py; the four imports as their import address table entries. */
.balign 4
.globl table
table:
time_get_time:   .long 0
copy_rect:       .long 0
bit_blt:         .long 0
sleep:           .long 0
select_object:   .long 0
fill_solid_rect: .long 0
draw_cells:      .long 0
draw_row:        .long 0
paint:           .long 0
ftol:            .long 0
end_thread:      .long 0
begin_thread:    .long 0
thread:          .long 0
back:            .long 0
.globl end
end:
