; Reads the start of the flash disk and prints it, to prove the flash reader and its pins on the real board.
; Write a disk with build/upload_disk.sh first. Runs once: press the reset button to repeat it.

UART_TX      = $9820    ; write: send a byte
UART_BUSY    = $9821    ; read:  0 = ready, bit 7 set = still sending
FLASH_ADDR   = $9860    ; write: address in the flash, low byte first
FLASH_CMD    = $9863    ; write: 1 = read 256 bytes into the buffer
FLASH_STATUS = $9864    ; read:  bit 7 = busy, bit 6 = failed
FLASH_BUFFER = $9B00

text         = $10      ; address of the text being printed

        .org $C000
reset:
        cld
        ldx #$FF
        txs
        lda #<title
        ldx #>title
        jsr puts

        lda #0
        sta FLASH_ADDR
        sta FLASH_ADDR+1
        sta FLASH_ADDR+2
        lda #1
        sta FLASH_CMD
        ldx #0          ; a read takes under 1 ms, so give up after a few thousand tries
        ldy #0
busy:
        bit FLASH_STATUS
        bpl finished
        inx
        bne busy
        iny
        cpy #16
        bne busy
        lda #<stuck
        ldx #>stuck
        jmp report

finished:
        bvs failure
        ldy #0          ; print the first 32 bytes, the disk label's directory entry
dump:
        lda FLASH_BUFFER,y
        jsr puthex
        lda #' '
        jsr putc
        iny
        tya
        and #15
        bne dump
        jsr newline
        cpy #32
        bne dump

        ldy #17         ; compare the state, type and name
compare:
        lda FLASH_BUFFER,y
        cmp label,y
        bne wrong
        dey
        bpl compare
        lda #<good
        ldx #>good
        jmp report
wrong:
        lda #<bad
        ldx #>bad
        jmp report
failure:
        lda #<failed
        ldx #>failed
report:
        jsr puts
done:
        jmp done

; Print the text at A (low) and X (high), up to a zero byte
puts:
        sta text
        stx text+1
        ldy #0
puts_next:
        lda (text),y
        beq puts_end
        jsr putc
        iny
        bne puts_next
puts_end:
        rts

newline:
        lda #13
        jsr putc
        lda #10
        jmp putc

; Print A as two hex digits
puthex:
        pha
        lsr
        lsr
        lsr
        lsr
        jsr putdigit
        pla
        and #15
putdigit:
        cmp #10
        bcc digit
        adc #6          ; carry is set, so this adds 7, for A to F
digit:
        adc #'0'

; Print the character in A
putc:
        sta UART_TX
putc_wait:
        bit UART_BUSY
        bmi putc_wait
        rts

label:  .byte 1, 0, "COOP128 DISK 1  "

title:  .byte 13, 10, "COOP128 disk label test", 13, 10, 0
good:   .byte "PASS: this is a COOP128 disk", 13, 10, 0
bad:    .byte "FAIL: the disk label is missing or wrong", 13, 10, 0
stuck:  .byte "FAIL: the flash reader stayed busy", 13, 10, 0
failed: .byte "FAIL: the read command failed", 13, 10, 0

unused:
        rti             ; NMI and IRQ are not used

        .org $FFFA
        .word unused    ; NMI vector
        .word reset     ; Reset vector
        .word unused    ; IRQ/BRK vector
