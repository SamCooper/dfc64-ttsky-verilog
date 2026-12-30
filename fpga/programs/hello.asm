; Sends a line of text over the UART once, then stops.

UART_TX   = $9820       ; write: send a byte
UART_BUSY = $9821       ; read:  0 = ready, 1 = still sending

        .org $C000
reset:
        ldx #0
next:
        lda message,x
        beq done        ; a zero byte marks the end
        sta UART_TX
wait:
        lda UART_BUSY
        bne wait
        inx
        bne next        ; up to 255 characters
done:
        jmp done

message:
        .byte "Hello from COOP128", 13, 10, 0

unused:
        rti             ; NMI and IRQ are not used

        .org $FFFA
        .word unused    ; NMI vector
        .word reset     ; Reset vector
        .word unused    ; IRQ/BRK vector
