; Echoes every character it receives, until Esc is pressed. Runs from the flash disk.
; programs/echo.asm is the version that runs from ROM.

        .include "../coop128.inc"

ESC     = 27
ENTER   = 13

        .org $0400
        lda #<intro
        ldx #>intro
        jsr PUTS
next:
        jsr GETC
        cmp #ESC
        beq done
        jsr PUTC            ; keeps A
        cmp #ENTER
        bne next
        lda #10             ; Enter sends only 13, so add the 10 that starts a new line
        jsr PUTC
        jmp next
done:
        rts                 ; back to the menu

intro:  .byte "Type something. Esc returns to the menu.", 13, 10, 0
