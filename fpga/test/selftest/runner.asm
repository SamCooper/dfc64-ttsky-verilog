; Runs every test program in the table that gen_selftest.py builds, checks the RAM each one
; leaves behind, and reports over the UART. gen_selftest.py copies this file into
; selftest.asm and adds the test programs, the table and the vectors. The programs are packed in
; the ROM and are unpacked into RAM from $4000 before the first test.
;
; For each test:
;   1. print its number and name (so if the CPU hangs, the last name printed is the culprit)
;   2. clear the zero page and stack, start the performance counter, then jump to the test; it
;      ends with JMP selftest_done, which stops the counter
;   3. copy the zero page and stack to SHADOW, because the checks below need both
;   4. compare each expected byte, then clear it
;   5. check that the pages the test uses are now all zero, so stray writes are caught too
;
; Table record: name, 0, entry address, BRK handler address,
;               expected bytes as (address high, address low, value)..., 0,
;               other pages to check (address high)..., 0
; The table ends with an empty name.
;
; The counter isn't cleared between tests, so at the end it holds the CPU clocks of all of them,
; without the printing and checking.

UART_TX   = $9820       ; write: send a byte
UART_BUSY = $9821       ; read:  0 = ready, bit 7 set = still sending
PERF_CTRL = $9870       ; write: 4 = clear, 1 = count CPU clocks, 0 = stop
PERF_COUNT = $9874      ; read:  the count, 4 bytes, low byte first

SHADOW    = $3800       ; copy of $0000-$01FF after a test
v_entry   = $3A00       ; these survive while a test runs; no test uses $3800-$3AFF
v_brk     = $3A02
v_tp      = $3A04
v_num     = $3A06       ; tests started
v_failed  = $3A07       ; tests failed

tp        = $02         ; table pointer            (zero page: only used between tests)
pp        = $04         ; address being checked
sptr      = $06         ; string being printed
want      = $08
got       = $09
errs      = $0A         ; wrong bytes found in this test
num       = $0B
lead      = $0C
save_y    = $0D
count     = $0E         ; 4 bytes
dst       = pp          ; while unpacking
sum       = want        ; 2 bytes, while checking the unpacked programs

MAX_LINES = 4           ; wrong bytes listed per test

; Every test ends here. It comes first, so that its address is known when the tests are packed.
selftest_done:
        lda #$00
        sta PERF_CTRL
        jmp check_test

reset:
        sei
        cld
        ldx #$FF
        txs

        ; Clear RAM from $0200 up. The zero page and stack are cleared before each test.
        lda #$00
        sta pp
        lda #$02
        sta pp+1
        ldy #$00
        ldx #$3E        ; pages $02-$3F
        tya
clear_ram:
        sta (pp),y
        iny
        bne clear_ram
        inc pp+1
        dex
        bne clear_ram

        lda #<msg_title
        ldy #>msg_title
        jsr print
        jsr unpack
        jsr check_programs
        beq programs_ok
        lda #<msg_ram
        ldy #>msg_ram
        jsr print
        jmp stop
programs_ok:
        lda #$04
        sta PERF_CTRL
        lda #<table
        sta tp
        lda #>table
        sta tp+1

next_test:
        ldy #$00
        lda (tp),y
        bne run_test
        jmp finished

run_test:
        inc v_num
        lda v_num
        jsr print_dec
        lda #<msg_of
        ldy #>msg_of
        jsr print
print_name:
        ldy #$00
        lda (tp),y
        beq name_done
        jsr putc
        lda #$01
        jsr advance
        jmp print_name
name_done:
        lda #$20
        jsr putc

        ldy #$01
        lda (tp),y
        sta v_entry
        iny
        lda (tp),y
        sta v_entry+1
        iny
        lda (tp),y
        sta v_brk
        iny
        lda (tp),y
        sta v_brk+1
        lda #$05
        jsr advance
        lda tp
        sta v_tp
        lda tp+1
        sta v_tp+1

        ldx #$00
        txa
clear_low:
        sta $00,x
        sta $0100,x
        inx
        bne clear_low
        tay
        lda #$01
        sta PERF_CTRL
        jmp (v_entry)

; ----------------------------------------------------------------- check what the test left

check_test:
        cld
        ldx #$00
copy_low:
        lda $00,x
        sta SHADOW,x
        lda $0100,x
        sta SHADOW+$0100,x
        inx
        bne copy_low
        dex
        txs             ; SP = $FF
        lda v_tp
        sta tp
        lda v_tp+1
        sta tp+1
        lda #$00
        sta errs

check_byte:
        ldy #$00
        lda (tp),y
        beq bytes_done
        sta pp+1
        iny
        lda (tp),y
        sta pp
        iny
        lda (tp),y
        sta want
        ldy #$00
        lda (pp),y
        sta got
        cmp want
        beq byte_ok
        jsr mismatch
byte_ok:
        ldy #$00
        tya
        sta (pp),y
        lda #$03
        jsr advance
        jmp check_byte
bytes_done:
        lda #$01
        jsr advance

        lda #>SHADOW            ; the zero page and stack: every test uses them
        sta pp+1
        jsr scan_page
        inc pp+1
        jsr scan_page
check_page:
        ldy #$00
        lda (tp),y
        beq pages_done
        sta pp+1
        jsr scan_page
        lda #$01
        jsr advance
        jmp check_page
pages_done:
        lda #$01
        jsr advance

        lda errs
        bne test_failed
        lda #<msg_ok
        ldy #>msg_ok
        jsr print
        jmp next_test
test_failed:
        inc v_failed
        jmp next_test

; ----------------------------------------------------------------- all tests done

; Each test leaves its own pages clear, so anything left in RAM is a stray write to a page
; that the test which made it does not use.
finished:
        lda #<msg_sweep
        ldy #>msg_sweep
        jsr print
        lda #$00
        sta errs
        lda #$02
        sta pp+1
sweep:
        jsr scan_page
        inc pp+1
        lda pp+1
        cmp #>SHADOW
        bne sweep_next
        lda #$3B        ; skip the runner's own pages
        sta pp+1
sweep_next:
        cmp #$40
        bne sweep
        lda errs
        bne result
        lda #<msg_ok
        ldy #>msg_ok
        jsr print

result:
        lda #<msg_clocks
        ldy #>msg_clocks
        jsr print
        jsr print_count
        lda #<msg_newline
        ldy #>msg_newline
        jsr print
        lda v_failed
        ora errs
        bne result_fail
        lda #<msg_pass
        ldy #>msg_pass
        jsr print
        jmp stop
result_fail:
        lda #<msg_fail
        ldy #>msg_fail
        jsr print
        lda v_failed
        jsr print_dec
        lda #<msg_failed
        ldy #>msg_failed
        jsr print
stop:
        jmp stop

; ----------------------------------------------------------------- subroutines

; Unpack the test programs from `packed` to RAM. A control byte says what follows:
;   $00      the end
;   $01-$7F  that many bytes to copy
;   $80-$FF  the address of (control - $7D) bytes, already unpacked, to copy again
unpack:
        lda #<packed
        sta tp
        lda #>packed
        sta tp+1
        lda #<PROGRAMS
        sta dst
        lda #>PROGRAMS
        sta dst+1
unpack_next:
        jsr unpack_read
        tax
        beq unpack_end
        bmi unpack_again
unpack_copy:
        jsr unpack_read
        jsr unpack_write
        dex
        bne unpack_copy
        beq unpack_next         ; always
unpack_again:
        sec
        sbc #$7D
        tax
        jsr unpack_read
        sta sptr
        jsr unpack_read
        sta sptr+1
unpack_repeat:
        ldy #$00
        lda (sptr),y
        inc sptr
        bne unpack_same_page
        inc sptr+1
unpack_same_page:
        jsr unpack_write
        dex
        bne unpack_repeat
        beq unpack_next         ; always
unpack_read:
        ldy #$00
        lda (tp),y
        inc tp
        bne unpack_end
        inc tp+1
unpack_end:
        rts
unpack_write:
        ldy #$00
        sta (dst),y
        inc dst
        bne unpack_end
        inc dst+1
        rts

; Add up the unpacked programs, up to dst. Returns Z set if the sum is right.
check_programs:
        lda #<PROGRAMS
        sta sptr
        lda #>PROGRAMS
        sta sptr+1
        ldy #$00
        sty sum
        sty sum+1
check_add:
        lda (sptr),y
        clc
        adc sum
        sta sum
        bcc check_no_carry
        inc sum+1
check_no_carry:
        inc sptr
        bne check_more
        inc sptr+1
check_more:
        lda sptr
        cmp dst
        bne check_add
        lda sptr+1
        cmp dst+1
        bne check_add
        lda sum
        cmp #<PROGRAMS_SUM
        bne check_end
        lda sum+1
        cmp #>PROGRAMS_SUM
check_end:
        rts

; Print the performance counter in decimal: divide by 10 until nothing is left, then print the
; remainders in reverse.
print_count:
        ldx #$03
read_count:
        lda PERF_COUNT,x
        sta count,x
        dex
        bpl read_count
        inx                     ; X = number of digits
count_digit:
        lda #$00
        ldy #32
count_bit:
        asl count
        rol count+1
        rol count+2
        rol count+3
        rol a
        cmp #10
        bcc count_bit_done
        sbc #10
        inc count
count_bit_done:
        dey
        bne count_bit
        pha
        inx
        lda count
        ora count+1
        ora count+2
        ora count+3
        bne count_digit
count_print:
        pla
        jsr print_digit
        dex
        bne count_print
        rts

; Check that the page at pp+1 is all zero; report and clear anything that is not.
scan_page:
        lda #$00
        sta pp
        tay
scan_byte:
        lda (pp),y
        bne scan_bad
scan_next:
        iny
        bne scan_byte
        rts
scan_bad:
        sta got
        lda #$00
        sta want
        sta (pp),y
        sty save_y
        sty pp
        jsr mismatch
        lda #$00
        sta pp
        ldy save_y
        jmp scan_next

; Report that the byte at pp is got, not want.
mismatch:
        lda errs
        bne mismatch_line
        lda #<msg_test_fail
        ldy #>msg_test_fail
        jsr print
mismatch_line:
        lda errs
        cmp #MAX_LINES
        beq mismatch_end        ; listed enough; errs stays at the limit
        inc errs
        lda #<msg_addr
        ldy #>msg_addr
        jsr print
        lda pp+1
        cmp #>SHADOW
        bcc mismatch_high
        cmp #>(SHADOW+$0200)
        bcs mismatch_high
        and #$01                ; a shadow page: print the address it was copied from
mismatch_high:
        jsr print_hex
        lda pp
        jsr print_hex
        lda #<msg_want
        ldy #>msg_want
        jsr print
        lda want
        jsr print_hex
        lda #<msg_got
        ldy #>msg_got
        jsr print
        lda got
        jsr print_hex
        lda #<msg_newline
        ldy #>msg_newline
        jsr print
mismatch_end:
        rts

; tp = tp + A
advance:
        clc
        adc tp
        sta tp
        bcc advance_end
        inc tp+1
advance_end:
        rts

; Print the zero-terminated string at A (low), Y (high).
print:
        sta sptr
        sty sptr+1
        ldy #$00
print_char:
        lda (sptr),y
        beq print_end
        jsr putc
        iny
        bne print_char
print_end:
        rts

; Print A as two hex digits.
print_hex:
        pha
        lsr a
        lsr a
        lsr a
        lsr a
        jsr print_digit
        pla
        and #$0F
print_digit:
        cmp #$0A
        bcc print_decimal_digit
        clc
        adc #$07                ; 'A' - '0' - 10
print_decimal_digit:
        clc
        adc #$30
        jmp putc

; Print A in decimal, without leading zeros.
print_dec:
        sta num
        lda #$00
        sta lead
        lda #100
        jsr dec_digit
        lda #10
        jsr dec_digit
        lda num
        jmp print_digit
dec_digit:
        sta want                ; the digit's place value
        ldx #$00
dec_sub:
        lda num
        cmp want
        bcc dec_show
        sbc want                ; C is set
        sta num
        inx
        bne dec_sub
dec_show:
        txa
        ora lead
        beq dec_end             ; still a leading zero
        lda #$01
        sta lead
        txa
        jmp print_digit
dec_end:
        rts

; Send A once the UART is ready. Keeps X and Y.
putc:
        pha
putc_wait:
        lda UART_BUSY
        bne putc_wait
        pla
        sta UART_TX
        rts

brk_entry:
        jmp (v_brk)
nmi_entry:
        rti

msg_title:
        .byte 13, 10, "S6502C self-test", 13, 10, 0
msg_ok:
        .byte "ok", 13, 10, 0
msg_test_fail:
        .byte "FAIL", 13, 10, 0
msg_addr:
        .byte "  $", 0
msg_want:
        .byte " want ", 0
msg_got:
        .byte " got ", 0
msg_newline:
        .byte 13, 10, 0
msg_sweep:
        .byte "stray writes ", 0
msg_ram:
        .byte "RESULT: FAIL, the RAM from $4000 does not hold the test programs", 13, 10, 0
msg_clocks:
        .byte "CPU clocks in the tests: ", 0
msg_fail:
        .byte "RESULT: FAIL, ", 0
