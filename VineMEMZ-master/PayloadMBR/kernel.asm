use16
org 0x7c00

%include "decompress.asm"

compressorDone:
	sti
	cld

	mov ax, 0x7C0
	mov fs, ax

	mov ax, daddr
	mov ds, ax
	mov es, ax

	mov si, uncompressed

	lodsb
	mov [fs:num_frames], al
	xor ah, ah
	mov cx, ax
	push cx

	lodsb
	mov [fs:palette_count], al
	xor ah, ah
	mov cx, ax

	mov ax, 13h
	int 10h

	xor bx, bx
setcolor:
	mov dx, 0x3C8
	mov al, bl
	out dx, al
	inc bx

	mov dx, 0x3C9

	lodsb
	out dx, al
	lodsb
	out dx, al
	lodsb
	out dx, al

	loop setcolor

	mov [fs:frame_table_off], si

	mov word [fs:current_frame], 0

anim_loop:
	mov si, [fs:frame_table_off]
	mov ax, [fs:current_frame]
	mov bx, 6
	mul bx
	add si, ax

	lodsw
	mov dx, ax
	add dx, uncompressed
	push dx
	lodsw
	mov dx, ax
	push dx
	lodsw
	mov [fs:delay_ticks], ax

	mov ax, 0x0900
	mov es, ax
	xor di, di

	pop cx
	pop si

rle_decode:
	jcxz rle_done
rle_next:
	lodsb
	mov bl, al
	dec cx
	test bl, 0x80
	jnz rle_run
rle_lit:
	and bx, 0x7F
	inc bx
rle_lit_loop:
	jcxz rle_lit_copy_done
	lodsb
	stosb
	dec cx
	dec bx
	jnz rle_lit_loop
	jmp rle_decode
rle_lit_copy_done:
	mov al, bl
rle_run:
	mov bh, 0
	and bl, 0x7F
	inc bx
	lodsb
	dec cx
rle_run_loop:
	stosb
	dec bx
	jnz rle_run_loop
	jmp rle_decode
rle_done:

	mov ax, 0x0900
	mov ds, ax
	xor si, si
	mov ax, 0xA000
	mov es, ax
	xor di, di
	mov cx, 32000
	rep movsw

	mov ax, daddr
	mov ds, ax

	mov ax, [fs:delay_ticks]
	test ax, ax
	jnz delay_begin
	mov ax, 1
delay_begin:
	mov bx, 10
	mul bx
	add ax, 27
	mov bl, 55
	div bl
	mov cl, al
	test cl, cl
	jnz wait_start
	mov cl, 1
wait_start:
	xor ax, ax
	mov gs, ax
	mov eax, [gs:0x046C]
	mov [fs:start_tick], eax
wait_loop:
	mov eax, [gs:0x046C]
	sub eax, [fs:start_tick]
	cmp al, cl
	jb wait_loop

	mov ax, [fs:current_frame]
	inc ax
	mov bl, [fs:num_frames]
	xor bh, bh
	cmp ax, bx
	jb no_wrap
	xor ax, ax
no_wrap:
	mov [fs:current_frame], ax

	jmp anim_loop


num_frames      db 0
palette_count   db 0
frame_table_off dw 0
current_frame   dw 0
delay_ticks     dw 0
start_tick      dd 0


daddr:        equ 0x07E0
compressed:   equ 0x0000

times 510 - ($ - $$) db 0
dw 0xAA55

comp: incbin "Data/data.bin"
compsize: equ $ - comp

uncompressed: equ compressed + compsize

times 65536 - ($ - $$) db 0
