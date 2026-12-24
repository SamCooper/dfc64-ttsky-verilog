; Sends 'a' over the UART forever.

UART_TX   = $7F00       ; write: send a byte
UART_BUSY = $7F01       ; read:  0 = ready, 1 = still sending

        .org $C000
reset:
        lda #'a'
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
