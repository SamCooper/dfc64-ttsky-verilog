; The menu ROM's calls, for programs that run from the flash disk. See disk-and-menu.md.

EXIT       = $FF00      ; JMP here to go back to the menu
PUTC       = $FF03      ; send the character in A
GETC       = $FF06      ; wait for a character, returned in A
CHECK      = $FF09      ; carry set if a character is waiting
PUTS       = $FF0C      ; send the text at A (low) and X (high), up to a zero byte. Changes A, X and Y

NMI_VECTOR = $03FA      ; address of the NMI handler
IRQ_VECTOR = $03FE      ; address of the IRQ and BRK handler
