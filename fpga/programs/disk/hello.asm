; Sends a line of text over the UART once, then returns to the menu. Runs from the flash disk.
; programs/hello.asm is the version that runs from ROM.

        .include "../coop128.inc"

        .org $4000
reset:
        lda #<message
        ldx #>message
        jsr PUTS
        rts

message:
        .byte "Hello from COOP128", 13, 10, 0
