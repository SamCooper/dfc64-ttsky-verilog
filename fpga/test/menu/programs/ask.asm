; For test/run_disk.sh: uses every ROM call except CHECK, and returns with RTS.
        .include "../../../programs/coop128.inc"
        .org $0400
        lda #<question
        ldx #>question
        jsr PUTS
        jsr GETC
        jsr PUTC
        rts
question:
        .byte "Which key? ", 0
