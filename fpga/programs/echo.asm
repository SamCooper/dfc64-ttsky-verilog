; Echoes every character received over the UART back to the sender.

UART_TX    = $9020      ; write: send a byte
UART_BUSY  = $9021      ; read:  0 = ready, bit 7 set = still sending
UART_RX    = $9022      ; read:  received character; reading it frees the buffer
RX_READY   = $9023      ; read:  bit 7 set = character waiting, 0 = nothing yet

        .org $C000
reset:
        lda RX_READY
        bpl reset       ; wait for a character
        lda UART_RX
        sta UART_TX
wait:
        lda UART_BUSY
        bne wait
        jmp reset

unused:
        rti             ; NMI and IRQ are not used

        .org $FFFA
        .word unused    ; NMI vector
        .word reset     ; Reset vector
        .word unused    ; IRQ/BRK vector
