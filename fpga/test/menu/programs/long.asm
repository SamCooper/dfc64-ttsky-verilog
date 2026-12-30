; For test/run_disk.sh: a program of several pages, loaded partly into the second 16 KB of RAM, which returns
; with EXIT. The checksum covers the padding.
        .include "../../../programs/coop128.inc"
        .org $3A80
        jmp start
        .org $4500
start:
        lda #<text
        ldx #>text
        jsr PUTS
        jmp EXIT
text:   .byte "Hello from $4500", 13, 10, 0
