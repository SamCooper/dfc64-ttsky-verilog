; The menu ROM: lists the programs on the flash disk, and loads and runs the one that is chosen.
; It also has the calls at $FF00 that programs use. Both are described in disk-and-menu.md.

UART_TX      = $9820    ; write: send a byte
UART_BUSY    = $9821    ; read:  bit 7 = still sending
UART_RX      = $9822    ; read:  received character; reading it frees the buffer
UART_READY   = $9823    ; read:  bit 7 = character waiting
BANK         = $980A    ; write: RAM bank at $4000-$7FFF. The test image ignores it
FLASH_ADDR   = $9860    ; address in the flash, low byte first; moves on by 256 after each read
FLASH_CMD    = $9863    ; write: 1 = read 256 bytes into the buffer
FLASH_STATUS = $9864    ; read:  bit 7 = busy, bit 6 = failed
FLASH_BUFFER = $9B00

NMI_VECTOR   = $03FA    ; programs can change these two
IRQ_VECTOR   = $03FE

; Zero page used by the ROM calls, and so not free for programs
rom_text     = $F0      ; 2 bytes: the text being sent

; The menu's own memory. A program may use all of this while it runs
entry        = $10      ; 2 bytes: the directory entry being looked at
pages        = $12      ; directory pages still to read
number       = $13      ; number of the program being listed or looked for
choice       = $14      ; number that was typed
digits       = $15      ; how many digits were typed
pointer      = $16      ; 2 bytes: where in RAM the program is being put or checked
left         = $18      ; 2 bytes: how much of it is left
crc          = $1A      ; 2 bytes
temp         = $1C
record       = $0200    ; 32 bytes: a copy of the chosen program's directory entry
typed        = $0220    ; 3 bytes: the digits

; Places in a directory entry
STATE        = 0
TYPE         = 1
NAME         = 2
LOAD         = 18
RUN          = 20
LENGTH       = 22
BLOCK        = 25
CHECKSUM     = 27

        .org $C000

; ---- Start-up, and the return from a program ----

reset:
exit:
        sei
        cld
        ldx #$FF
        txs
        lda #1
        sta BANK
        lda #<do_nothing
        sta NMI_VECTOR
        lda #>do_nothing
        sta NMI_VECTOR+1
        lda #<irq_or_brk
        sta IRQ_VECTOR
        lda #>irq_or_brk
        sta IRQ_VECTOR+1

; ---- The list ----

menu:
        lda #<title
        ldx #>title
        jsr puts
        lda #0
        sta number
        jsr first_program
list:
        bcs list_end
        inc number
        lda number
        jsr put_number
        lda #' '
        jsr putc
        jsr put_name
        jsr newline
        jsr next_program
        jmp list
list_end:
        cmp #0
        bne no_list
        lda number
        bne ask
        lda #<no_programs
        ldx #>no_programs
        bne wait_to_retry       ; always taken
no_list:
        jsr error_text
wait_to_retry:
        jsr puts
        lda #<retry
        ldx #>retry
        jsr puts
        jsr getc
        jmp menu

; ---- The choice ----

ask:
        lda #<prompt
        ldx #>prompt
        jsr puts
        jsr get_number
        lda digits
        beq menu                ; Enter alone shows the list again
        lda choice
        beq not_listed
        sta number
        jsr first_program
find:
        bcs find_end
        dec number
        beq found
        jsr next_program
        jmp find
find_end:
        cmp #0
        bne ask_again           ; A says what went wrong
not_listed:
        lda #ERROR_NUMBER
ask_again:
        jsr error_text
        jsr puts
        jmp ask

found:
        ldy #31                 ; the flash buffer is about to be reused, so keep a copy of the entry
copy_entry:
        lda (entry),y
        sta record,y
        dey
        bpl copy_entry
        lda #<record
        sta entry
        lda #>record
        sta entry+1
        lda #<loading
        ldx #>loading
        jsr puts
        jsr put_name
        jsr newline
        jsr check_entry
        bcs ask_again
        jsr load_file
        bcs ask_again
        jsr check_file
        bcs ask_again

        jsr launch              ; so that RTS in the program comes back here
        jmp exit
launch:
        jmp (record+RUN)

; ---- The directory ----

; Find the first program on the disk, or the next one. Carry clear: `entry` points to it. Carry set:
; A is 0 if there are no more, or an error number.
first_program:
        lda #0
        sta FLASH_ADDR
        sta FLASH_ADDR+1
        sta FLASH_ADDR+2
        sta entry
        lda #>FLASH_BUFFER
        sta entry+1
        lda #15
        sta pages
        jsr read_flash
        bcs directory_error
        ldy #17                 ; compare the disk label's state, type and name
compare_label:
        lda FLASH_BUFFER,y
        cmp label,y
        bne no_label
        dey
        bpl compare_label
next_program:
        clc
        lda entry
        adc #32
        sta entry
        bne look
        dec pages               ; that was the last entry in this page
        bmi no_more
        jsr read_flash
        bcs directory_error
look:
        ldy #STATE
        lda (entry),y
        cmp #$FF
        beq no_more
        cmp #1
        bne next_program        ; deleted
        iny                     ; TYPE
        cmp (entry),y
        bne next_program        ; not a program
        clc
        rts
no_more:
        lda #0
        sec
        rts
no_label:
        lda #ERROR_DISK
        sec
directory_error:
        rts

; Read the next 256 bytes of the flash into the buffer. Carry set if it fails, with the error in A
read_flash:
        lda #1
        sta FLASH_CMD
        ldx #0                  ; a read takes under 1 ms, so give up after a few thousand tries
        ldy #0
read_wait:
        bit FLASH_STATUS
        bpl read_done
        inx
        bne read_wait
        iny
        cpy #16
        bne read_wait
        beq read_failed         ; always taken
read_done:
        bvs read_failed
        clc
        rts
read_failed:
        lda #ERROR_FLASH
        sec
        rts

; ---- Loading ----

; Check that the entry in `record` makes sense, so that a bad one can't overwrite the wrong RAM
check_entry:
        lda record+LENGTH+2
        bne bad_entry
        lda record+LENGTH
        ora record+LENGTH+1
        beq bad_entry
        lda record+LOAD+1
        cmp #$04
        bcc bad_entry
        clc                     ; pointer = the address after the end
        lda record+LOAD
        adc record+LENGTH
        sta pointer
        lda record+LOAD+1
        adc record+LENGTH+1
        sta pointer+1
        bcs bad_entry
        cmp #$80
        bcc end_ok
        bne bad_entry
        lda pointer             ; exactly $8000 is allowed
        bne bad_entry
end_ok:
        lda record+RUN          ; load <= run
        cmp record+LOAD
        lda record+RUN+1
        sbc record+LOAD+1
        bcc bad_entry
        lda record+RUN          ; run < end
        cmp pointer
        lda record+RUN+1
        sbc pointer+1
        bcs bad_entry
        lda record+BLOCK+1      ; blocks 1 to 1023
        cmp #4
        bcs bad_entry
        ora record+BLOCK
        beq bad_entry
        clc
        rts
bad_entry:
        lda #ERROR_ENTRY
        sec
        rts

; Point `pointer` and `left` at the whole file
whole_file:
        lda record+LOAD
        sta pointer
        lda record+LOAD+1
        sta pointer+1
        lda record+LENGTH
        sta left
        lda record+LENGTH+1
        sta left+1
        rts

; Copy the file from the flash to RAM
load_file:
        lda record+BLOCK        ; flash address = block * 4096
        ldx #4
        ldy record+BLOCK+1
        sty temp
times_16:
        asl
        rol temp
        dex
        bne times_16
        sta FLASH_ADDR+1
        lda temp
        sta FLASH_ADDR+2
        lda #0
        sta FLASH_ADDR
        jsr whole_file
load_page:
        lda left+1
        beq load_rest
        jsr read_flash
        bcs load_end
        ldy #0
copy_page:
        lda FLASH_BUFFER,y
        sta (pointer),y
        iny
        bne copy_page
        inc pointer+1
        dec left+1
        jmp load_page
load_rest:
        lda left
        beq load_good
        jsr read_flash
        bcs load_end
        ldy #0
copy_rest:
        lda FLASH_BUFFER,y
        sta (pointer),y
        iny
        cpy left
        bne copy_rest
load_good:
        clc
load_end:
        rts

; Work out the checksum of the file in RAM, and compare it with the directory's
check_file:
        lda #$FF
        sta crc
        sta crc+1
        jsr whole_file
        ldy #0
check_page:
        lda left+1
        beq check_rest
check_page_byte:
        lda (pointer),y
        jsr add_to_crc
        iny
        bne check_page_byte
        inc pointer+1
        dec left+1
        jmp check_page
check_rest:
        cpy left
        beq check_compare
        lda (pointer),y
        jsr add_to_crc
        iny
        bne check_rest          ; always taken
check_compare:
        lda crc
        cmp record+CHECKSUM
        bne bad_checksum
        lda crc+1
        cmp record+CHECKSUM+1
        bne bad_checksum
        clc
        rts
bad_checksum:
        lda #ERROR_CHECKSUM
        sec
        rts

; Add the byte in A to the CRC-16, a whole byte at a time. Changes X, keeps Y
add_to_crc:
        eor crc+1
        tax
        lda crc
        eor crc_high,x
        sta crc+1
        lda crc_low,x
        sta crc
        rts

; ---- Typing and printing ----

; Read a number of up to three digits into `choice`, and how many digits it had into `digits`
get_number:
        lda #0
        sta digits
type:
        jsr getc
        cmp #13
        beq typed_enter
        cmp #8
        beq rub_out
        cmp #127
        beq rub_out
        cmp #'0'
        bcc type                ; ignore anything that isn't a digit
        cmp #'9'+1
        bcs type
        ldx digits
        cpx #3
        beq type
        sta typed,x
        inc digits
        jsr putc
        jmp type
rub_out:
        lda digits
        beq type
        dec digits
        lda #8
        jsr putc
        lda #' '
        jsr putc
        lda #8
        jsr putc
        jmp type
typed_enter:
        jsr newline
        lda #0
        sta choice
        tax
add_digit:
        cpx digits
        beq number_done
        lda choice
        cmp #13                 ; 130 or more: there can't be that many programs
        bcs number_too_big
        asl                     ; choice * 10 + digit
        asl
        adc choice
        asl
        adc typed,x
        sec
        sbc #'0'
        sta choice
        inx
        bne add_digit           ; always taken
number_too_big:
        lda #255
        sta choice
number_done:
        rts

; Print the number in A, 0 to 255
put_number:
        ldx #0                  ; X = hundreds, Y = tens
        ldy #0
hundreds:
        cmp #100
        bcc tens
        sbc #100
        inx
        bne hundreds            ; always taken
tens:
        cmp #10
        bcc ones
        sbc #10
        iny
        bne tens                ; always taken
ones:
        pha
        txa
        beq no_hundreds
        jsr put_digit
        tya
        jmp put_tens
no_hundreds:
        tya
        beq no_tens
put_tens:
        jsr put_digit
no_tens:
        pla
put_digit:
        ora #'0'
        jmp putc

; Print the name in the directory entry, without the spaces at its end
put_name:
        ldy #NAME+15
trim:
        lda (entry),y
        cmp #' '
        bne trimmed
        dey
        cpy #NAME
        bcs trim
trimmed:
        sty temp
        ldy #NAME-1
name_next:
        cpy temp
        bcs name_end
        iny
        lda (entry),y
        jsr putc
        jmp name_next
name_end:
        rts

newline:
        lda #13
        jsr putc
        lda #10
        jmp putc

; Print A as two hex digits
put_hex:
        pha
        lsr
        lsr
        lsr
        lsr
        jsr put_hex_digit
        pla
        and #15
put_hex_digit:
        cmp #10
        bcc hex_digit
        adc #6                  ; carry is set, so this adds 7, for A to F
hex_digit:
        adc #'0'
        jmp putc

; Turn the error number in A into the address of its text, for puts
error_text:
        tay
        lda errors-2,y
        ldx errors-1,y
        rts

; ---- Interrupts ----

nmi:
        jmp (NMI_VECTOR)
irq:
        jmp (IRQ_VECTOR)

irq_or_brk:
        pha
        txa
        pha
        tsx
        lda $0103,x             ; the flags that were pushed
        and #$10
        bne was_brk
        pla
        tax
        pla
do_nothing:
        rti

was_brk:
        cld
        lda $0104,x             ; the address pushed is 2 after the BRK
        sec
        sbc #2
        tay
        lda $0105,x
        sbc #0
        pha
        tya
        pha
        lda #<brk_text
        ldx #>brk_text
        jsr puts
        pla
        tay
        pla
        jsr put_hex
        tya
        jsr put_hex
        jsr newline
        jmp exit

; ---- The ROM calls ----

putc:
        bit UART_BUSY
        bmi putc
        sta UART_TX
        rts

getc:
        bit UART_READY
        bpl getc
        lda UART_RX
        rts

check:
        clc
        bit UART_READY
        bpl check_done
        sec
check_done:
        rts

puts:
        sta rom_text
        stx rom_text+1
        ldy #0
puts_next:
        lda (rom_text),y
        beq puts_done
        jsr putc
        iny
        bne puts_next
        inc rom_text+1
        bne puts_next           ; always taken
puts_done:
        rts

; ---- Text ----

label:       .byte 1, 0, "COOP128 DISK 1  "
title:       .byte 13, 10, "COOP128 menu", 13, 10, 0
prompt:      .byte "Run which program? ", 0
loading:     .byte "Loading ", 0
no_programs: .byte "There are no programs on the disk", 13, 10, 0
retry:       .byte "Press a key to try again", 13, 10, 0
brk_text:    .byte 13, 10, "BRK at $", 0

; An error's number is twice its place in this table
errors:         .word flash_error, disk_error, number_error, entry_error, checksum_error
ERROR_FLASH     = 2
ERROR_DISK      = 4
ERROR_NUMBER    = 6
ERROR_ENTRY     = 8
ERROR_CHECKSUM  = 10
flash_error:    .byte "Can't read the flash", 13, 10, 0
disk_error:     .byte "There is no disk", 13, 10, 0
number_error:   .byte "There is no program with that number", 13, 10, 0
entry_error:    .byte "The program's directory entry is wrong", 13, 10, 0
checksum_error: .byte "The program is damaged: its checksum is wrong", 13, 10, 0

; ---- Checksum tables ----

; The CRC-16 (polynomial $1021) of each byte value, split into high and low bytes
crc_high:
        .byte $00, $10, $20, $30, $40, $50, $60, $70, $81, $91, $A1, $B1, $C1, $D1, $E1, $F1
        .byte $12, $02, $32, $22, $52, $42, $72, $62, $93, $83, $B3, $A3, $D3, $C3, $F3, $E3
        .byte $24, $34, $04, $14, $64, $74, $44, $54, $A5, $B5, $85, $95, $E5, $F5, $C5, $D5
        .byte $36, $26, $16, $06, $76, $66, $56, $46, $B7, $A7, $97, $87, $F7, $E7, $D7, $C7
        .byte $48, $58, $68, $78, $08, $18, $28, $38, $C9, $D9, $E9, $F9, $89, $99, $A9, $B9
        .byte $5A, $4A, $7A, $6A, $1A, $0A, $3A, $2A, $DB, $CB, $FB, $EB, $9B, $8B, $BB, $AB
        .byte $6C, $7C, $4C, $5C, $2C, $3C, $0C, $1C, $ED, $FD, $CD, $DD, $AD, $BD, $8D, $9D
        .byte $7E, $6E, $5E, $4E, $3E, $2E, $1E, $0E, $FF, $EF, $DF, $CF, $BF, $AF, $9F, $8F
        .byte $91, $81, $B1, $A1, $D1, $C1, $F1, $E1, $10, $00, $30, $20, $50, $40, $70, $60
        .byte $83, $93, $A3, $B3, $C3, $D3, $E3, $F3, $02, $12, $22, $32, $42, $52, $62, $72
        .byte $B5, $A5, $95, $85, $F5, $E5, $D5, $C5, $34, $24, $14, $04, $74, $64, $54, $44
        .byte $A7, $B7, $87, $97, $E7, $F7, $C7, $D7, $26, $36, $06, $16, $66, $76, $46, $56
        .byte $D9, $C9, $F9, $E9, $99, $89, $B9, $A9, $58, $48, $78, $68, $18, $08, $38, $28
        .byte $CB, $DB, $EB, $FB, $8B, $9B, $AB, $BB, $4A, $5A, $6A, $7A, $0A, $1A, $2A, $3A
        .byte $FD, $ED, $DD, $CD, $BD, $AD, $9D, $8D, $7C, $6C, $5C, $4C, $3C, $2C, $1C, $0C
        .byte $EF, $FF, $CF, $DF, $AF, $BF, $8F, $9F, $6E, $7E, $4E, $5E, $2E, $3E, $0E, $1E
crc_low:
        .byte $00, $21, $42, $63, $84, $A5, $C6, $E7, $08, $29, $4A, $6B, $8C, $AD, $CE, $EF
        .byte $31, $10, $73, $52, $B5, $94, $F7, $D6, $39, $18, $7B, $5A, $BD, $9C, $FF, $DE
        .byte $62, $43, $20, $01, $E6, $C7, $A4, $85, $6A, $4B, $28, $09, $EE, $CF, $AC, $8D
        .byte $53, $72, $11, $30, $D7, $F6, $95, $B4, $5B, $7A, $19, $38, $DF, $FE, $9D, $BC
        .byte $C4, $E5, $86, $A7, $40, $61, $02, $23, $CC, $ED, $8E, $AF, $48, $69, $0A, $2B
        .byte $F5, $D4, $B7, $96, $71, $50, $33, $12, $FD, $DC, $BF, $9E, $79, $58, $3B, $1A
        .byte $A6, $87, $E4, $C5, $22, $03, $60, $41, $AE, $8F, $EC, $CD, $2A, $0B, $68, $49
        .byte $97, $B6, $D5, $F4, $13, $32, $51, $70, $9F, $BE, $DD, $FC, $1B, $3A, $59, $78
        .byte $88, $A9, $CA, $EB, $0C, $2D, $4E, $6F, $80, $A1, $C2, $E3, $04, $25, $46, $67
        .byte $B9, $98, $FB, $DA, $3D, $1C, $7F, $5E, $B1, $90, $F3, $D2, $35, $14, $77, $56
        .byte $EA, $CB, $A8, $89, $6E, $4F, $2C, $0D, $E2, $C3, $A0, $81, $66, $47, $24, $05
        .byte $DB, $FA, $99, $B8, $5F, $7E, $1D, $3C, $D3, $F2, $91, $B0, $57, $76, $15, $34
        .byte $4C, $6D, $0E, $2F, $C8, $E9, $8A, $AB, $44, $65, $06, $27, $C0, $E1, $82, $A3
        .byte $7D, $5C, $3F, $1E, $F9, $D8, $BB, $9A, $75, $54, $37, $16, $F1, $D0, $B3, $92
        .byte $2E, $0F, $6C, $4D, $AA, $8B, $E8, $C9, $26, $07, $64, $45, $A2, $83, $E0, $C1
        .byte $1F, $3E, $5D, $7C, $9B, $BA, $D9, $F8, $17, $36, $55, $74, $93, $B2, $D1, $F0

; ---- Fixed addresses ----

        .org $FF00
        jmp exit                ; EXIT
        jmp putc                ; PUTC
        jmp getc                ; GETC
        jmp check               ; CHECK
        jmp puts                ; PUTS

        .org $FFFA
        .word nmi               ; NMI vector
        .word reset             ; Reset vector
        .word irq               ; IRQ/BRK vector
