"""Tests of the menu ROM, programs/menu.asm, on the 6502 reference model with a flash disk and a serial port.

Run with:  python3 -m pytest fpga/test/menu
test/run_disk.sh runs the same ROM on the real Verilog.
"""

import random
import shutil
import subprocess
import sys
from collections import deque
from pathlib import Path

import pytest

FPGA = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(FPGA / "build"), str(FPGA.parent / "test/asm_tests/tools")]
import make_disk as builder  # noqa: E402
import sim6502  # noqa: E402

I, D = sim6502.I, sim6502.D
MENU, PROMPT = "\r\nCOOP128 menu\r\n", "Run which program? "
RETRY = "Press a key to try again\r\n"


class Idle(Exception):
    """The program is waiting for a key that hasn't been typed."""


class Board(sim6502.CPU):
    """The CPU with 32 KB of RAM, the serial port and the flash reader."""

    def __init__(self, rom, disk):
        super().__init__({0x10000 - len(rom) + i: b for i, b in enumerate(rom)})
        self.disk = disk
        self.sent, self.typed = bytearray(), deque()
        self.polls = 0
        self.address, self.status, self.busy = 0, 0, 0
        self.buffer = bytes(256)
        self.stuck = self.fails = False         # faults in the flash reader
        self.bank = None
        self.written = set()                    # RAM addresses

    def rd(self, a):
        a &= 0xFFFF
        if a < 0x8000 or a >= 0xC000:
            return self.m[a]
        if a == 0x9821:
            return 0
        if a == 0x9822:
            return self.typed.popleft()
        if a == 0x9823:
            self.polls = 0 if self.typed else self.polls + 1
            if self.polls > 20:
                self.polls = 0
                raise Idle
            return 0x80 if self.typed else 0
        if a == 0x9864:
            self.busy = max(0, self.busy - 1)
            return 0x80 if self.stuck or self.busy else self.status
        if 0x9B00 <= a < 0x9C00:
            assert not self.busy, "read the flash buffer while busy"
            return self.buffer[a & 0xFF]
        raise AssertionError(f"read of ${a:04X}")

    def wr(self, a, v):
        a &= 0xFFFF
        if a < 0x8000:
            self.m[a] = v
            self.written.add(a)
        elif a == 0x9820:
            self.sent.append(v)
        elif a == 0x980A:
            self.bank = v
        elif 0x9860 <= a <= 0x9862:
            shift = 8 * (a - 0x9860)
            self.address = self.address & ~(0xFF << shift) | v << shift
        elif a == 0x9863:
            assert v == 1 and not self.busy
            self.busy, self.status = 5, 0x40 if self.fails else 0
            start = self.address & 0x3FFF00
            self.buffer = self.disk[start:start + 256].ljust(256, b"\xFF")
            self.address = (self.address + 256) & 0xFFFFFF
        else:
            raise AssertionError(f"write to ${a:04X}")

    def type(self, text="", steps=5_000_000):
        """Type something, run until the next key is wanted, and return what was printed."""
        self.typed.extend(text.encode())
        start = len(self.sent)
        try:
            for _ in range(steps):
                self.step()
        except Idle:
            return self.sent[start:].decode("ascii")
        raise AssertionError(f"never waited for a key; printed {bytes(self.sent[start:start + 200])}")


@pytest.fixture(scope="session")
def rom(tmp_path_factory):
    output = tmp_path_factory.mktemp("rom") / "menu.bin"
    subprocess.run([builder.VASM, "-quiet", "-Fbin", "-dotdir", "-o", output, FPGA / "programs/menu.asm"], check=True)
    return output.read_bytes()


@pytest.fixture
def program(tmp_path):
    """Assembles a program: (name, load address, bytes) for make_disk."""
    shutil.copy(FPGA / "programs/coop128.inc", tmp_path)

    def make(name, code, org="$0400"):
        source = tmp_path / f"{name}.asm"
        source.write_text(f'        .include "coop128.inc"\n        .org {org}\n{code}\n')
        return (name, *builder.assemble(source))
    return make


def start(rom, programs):
    """A board that has shown its menu, and what it printed."""
    board = Board(rom, builder.make_disk(programs))
    return board, board.type()


def with_entry(number, disk, **fields):
    """The disk with parts of a directory entry replaced."""
    places = dict(state=(0, 1), kind=(1, 1), load=(18, 2), run=(20, 2), length=(22, 3), block=(25, 2), check=(27, 2))
    disk = bytearray(disk)
    for name, value in fields.items():
        at, size = places[name]
        disk[32 * number + at:32 * number + at + size] = value.to_bytes(size, "little")
    return bytes(disk)


RETURN = b"\x60"        # RTS


# ---- The list ----

def test_list(rom):
    board, text = start(rom, [(name, 0x0400, RETURN) for name in ("hello", "echo", "sixteen_letters_")])
    assert text == MENU + "1 hello\r\n2 echo\r\n3 sixteen_letters_\r\n" + PROMPT
    assert board.bank == 1


@pytest.mark.parametrize("count", [6, 7, 8, 127])      # around a page of the directory, and a full one
def test_long_lists(rom, count):
    names = [f"p{i}" for i in range(1, count + 1)]
    _, text = start(rom, [(name, 0x0400, RETURN) for name in names])
    assert text == MENU + "".join(f"{i} p{i}\r\n" for i in range(1, count + 1)) + PROMPT


def test_deleted_and_data_files_are_not_listed_or_counted(rom, program):
    disk = builder.make_disk([(name, 0x0400, RETURN) for name in ("one", "gone", "data")]
                             + [program("last", "  lda #'!'\n  jmp PUTC")])
    disk = with_entry(3, with_entry(2, disk, state=0), kind=2)
    board = Board(rom, disk)
    assert board.type() == MENU + "1 one\r\n2 last\r\n" + PROMPT
    assert board.type("2\r").startswith("2\r\nLoading last\r\n!")


def test_unknown_states_are_not_listed(rom):
    disk = builder.make_disk([(name, 0x0400, RETURN) for name in ("odd", "good")])
    board = Board(rom, with_entry(1, disk, state=2, kind=2))
    assert board.type() == MENU + "1 good\r\n" + PROMPT


def test_no_programs(rom):
    _, text = start(rom, [])
    assert text == MENU + "There are no programs on the disk\r\n" + RETRY


@pytest.mark.parametrize("fault, message", [
    ("blank", "There is no disk"), ("label", "There is no disk"), ("version", "There is no disk"),
    ("stuck", "Can't read the flash"), ("fails", "Can't read the flash")])
def test_no_disk_then_retry(rom, fault, message):
    good = builder.make_disk([("hello", 0x0400, RETURN)])
    board = Board(rom, {"blank": b"", "label": b"\0" + good[1:], "version": good.replace(b"DISK 1", b"DISK 2")}
                  .get(fault, good))
    board.stuck, board.fails = fault == "stuck", fault == "fails"
    assert board.type() == MENU + message + "\r\n" + RETRY
    board.disk, board.stuck, board.fails = good, False, False
    assert board.type("x") == MENU + "1 hello\r\n" + PROMPT


# ---- The choice ----

def test_typing(rom, program):
    board, menu = start(rom, [program(f"p{i}", f"  lda #'A'+{i}\n  jmp PUTC") for i in range(12)])
    missing = "There is no program with that number\r\n" + PROMPT
    for number in ("0", "00", "13", "99", "127", "128", "130", "255", "256", "257", "999"):
        assert board.type(number + "\r") == number + "\r\n" + missing
    assert board.type("\r") == "\r\n" + menu                            # Enter alone: the list again
    assert board.type("x\n -1a2\r").startswith("12\r\nLoading p11\r\nL")  # not digits: ignored
    assert board.type("1234\r").startswith("123\r\n" + missing)         # a fourth digit: ignored
    rubout = "\b \b"
    assert board.type("\b\x7f12\x7f\b3\r").startswith(f"12{rubout}{rubout}3\r\nLoading p2\r\nC")
    assert board.type("012\r").startswith("012\r\nLoading p11\r\nL")


# ---- Loading ----

@pytest.mark.parametrize("load, size", [(0x0400, 1), (0x0400, 255), (0x04FF, 256), (0x0480, 257), (0x3FF0, 512),
                                        (0x7FFF, 1), (0x0400, 4096), (0x0400, 5000), (0x0400, 0x7C00)])
def test_file_is_loaded_exactly(rom, load, size):
    data = RETURN + random.Random(size).randbytes(size - 1)
    board, menu = start(rom, [("other", 0x0400, bytes(5000)), ("file", load, data)])
    assert board.type("2\r") == "2\r\nLoading file\r\n" + menu
    assert bytes(board.m[load:load + size]) == data
    assert {a for a in board.written if a >= 0x0400} == set(range(load, load + size))
    assert not {a for a in board.written if 0x0240 <= a < 0x03F0}


GOOD = dict(load=0x1000, run=0x1000, length=0x300, block=1)


@pytest.mark.parametrize("bad", [
    dict(load=0x03FF, run=0x0400), dict(load=0x0000, run=0x0000), dict(load=0x7D01, run=0x7D01),
    dict(load=0xFF00, run=0xFF00), dict(length=0), dict(length=0x010300), dict(length=0x7001), dict(length=0xFFFF),
    dict(run=0x0FFF), dict(run=0x1300), dict(run=0x0400), dict(run=0xC000), dict(block=0), dict(block=1024),
    dict(block=0xFFFF)], ids=str)
def test_bad_entries_are_refused(rom, bad):
    disk = builder.make_disk([("p", 0x1000, bytes(0x300))])
    board = Board(rom, with_entry(1, disk, **{**GOOD, **bad}))
    board.type()
    assert board.type("1\r") == "1\r\nLoading p\r\nThe program's directory entry is wrong\r\n" + PROMPT
    assert max(board.written) < 0x0400


@pytest.mark.parametrize("run", [0x1000, 0x1155, 0x12FF])
def test_run_address(rom, run):
    data = bytearray([0x02] * 0x300)            # not an instruction
    data[run - 0x1000] = RETURN[0]
    board = Board(rom, with_entry(1, builder.make_disk([("p", 0x1000, bytes(data))]), run=run))
    menu = board.type()
    assert board.type("1\r") == "1\r\nLoading p\r\n" + menu


@pytest.mark.parametrize("damage", ["bit", "pages", "short"])
def test_damaged_files_are_not_run(rom, damage):
    data = b"\x02" + random.Random(3).randbytes(999)
    disk = bytearray(builder.make_disk([("p", 0x0400, data)]))
    if damage == "bit":
        disk[4096 + 999] ^= 0x10
    elif damage == "pages":
        disk[4096 + 256:4096 + 768] = disk[4096 + 512:4096 + 768] + disk[4096 + 256:4096 + 512]
    else:
        disk = with_entry(1, disk, length=999)
    board = Board(rom, bytes(disk))
    board.type()
    assert board.type("1\r") == "1\r\nLoading p\r\nThe program is damaged: its checksum is wrong\r\n" + PROMPT


def test_flash_failure_while_loading(rom):
    board, menu = start(rom, [("p", 0x0400, RETURN + bytes(999))])
    board.fails = True
    assert board.type("1\r") == "1\r\nCan't read the flash\r\n" + PROMPT
    board.fails = False
    assert board.type("1\r") == "1\r\nLoading p\r\n" + menu


# ---- Running, and the ROM calls ----

def test_state_at_the_start_of_a_program(rom, program):
    board, _ = start(rom, [program("p", "  jsr GETC\n  rts")])
    board.type("1\r")
    assert board.p & I and not board.p & D
    assert board.sp == 0xFF - 2 - 2     # the address to return to the menu, and the one to return from GETC


@pytest.mark.parametrize("ending", ["rts", "jmp EXIT", "ldx #$20\n  txs\n  sed\n  jmp EXIT"])
def test_ways_back_to_the_menu(rom, program, ending):
    board, menu = start(rom, [program("p", f"  lda #0\n  sta NMI_VECTOR+1\n  sta IRQ_VECTOR+1\n  {ending}")])
    vectors = bytes(board.m[0x03FA:0x0400])
    for _ in range(3):
        assert board.type("1\r") == "1\r\nLoading p\r\n" + menu
        assert bytes(board.m[0x03FA:0x0400]) == vectors and not board.p & D


def test_brk(rom, program):
    board, menu = start(rom, [program("p", "  nop\n  brk\n  brk", org="$0AFE")])
    assert board.type("1\r") == "1\r\nLoading p\r\n\r\nBRK at $0AFF\r\n" + menu


def test_calls_keep_the_registers(rom, program):
    board, _ = start(rom, [program("p", """
        lda #'a'
        ldx #$12
        ldy #$34
        jsr PUTC
        sta $20
        jsr CHECK
        sta $21
        ror $22
        jsr GETC
        sta $23
        jsr CHECK
        ror $24
        stx $25
        sty $26
        jsr GETC
        rts""")])
    assert board.type("1\r").endswith("Loading p\r\na")
    assert board.type("q") == ""
    assert board.m[0x20] == board.m[0x21] == ord("a") and board.m[0x23] == ord("q")
    assert not board.m[0x22] & 0x80 and not board.m[0x24] & 0x80
    assert (board.m[0x25], board.m[0x26]) == (0x12, 0x34)


def test_check_sees_a_waiting_character(rom, program):
    board, _ = start(rom, [program("p", """
wait:   jsr CHECK
        bcc wait
        jsr CHECK
        ror $20
        jsr GETC
        jmp PUTC""")])
    assert board.type("1\rz").startswith("1\r\nLoading p\r\nz")
    assert board.m[0x20] & 0x80


def test_puts_long_text(rom, program):
    text = "".join(chr(33 + i % 90) for i in range(700)).replace('"', "x").replace("\\", "x")
    lines = "\n".join(f'  .byte "{text[i:i + 50]}"' for i in range(0, 700, 50))
    board, menu = start(rom, [program("p", f"  lda #<text\n  ldx #>text\n  jmp PUTS\ntext:\n{lines}\n  .byte 0")])
    assert board.type("1\r") == "1\r\nLoading p\r\n" + text + menu


def test_default_interrupt_handlers_do_nothing(rom, program):
    board, _ = start(rom, [program("p", "  lda #1\n  ldx #2\n  ldy #3\n  sec\n  cli\nloop: jmp loop")])
    board.typed.extend(b"1\r")
    while not (board.pc == 0x0408 and not board.p & I):
        board.step()
    state = (board.a, board.x, board.y, board.sp, board.p)
    board.irq = True
    board.step()
    assert board.pc >= 0xC000
    board.irq = False
    while board.pc >= 0xC000:
        board.step()
    assert (board.a, board.x, board.y, board.sp, board.p) == state
    board.nmi_pending = True
    board.step()
    assert board.pc >= 0xC000
    while board.pc >= 0xC000:
        board.step()
    assert (board.a, board.x, board.y, board.sp, board.p) == state


def test_programs_can_set_their_own_handlers(rom, program):
    board, menu = start(rom, [program("p", """
        lda #<handler
        sta IRQ_VECTOR
        lda #>handler
        sta IRQ_VECTOR+1
        brk
        .byte 0
        rts
handler:
        lda #'*'
        jsr PUTC
        rti""")])
    assert board.type("1\r") == "1\r\nLoading p\r\n*" + menu


def test_echo(rom):
    echo = ("echo", *builder.assemble(FPGA / "programs/disk/echo.asm"))
    board, menu = start(rom, [echo])
    assert board.type("1\r") == "1\r\nLoading echo\r\nType something. Esc returns to the menu.\r\n"
    assert board.type("Hi, 6502!\r\rx") == "Hi, 6502!\r\n\r\nx"
    assert board.type("\x1b") == menu


def test_call_addresses_match_the_include_file(rom):
    calls = [int(line.split("$")[1][:4], 16) for line in (FPGA / "programs/coop128.inc").read_text().splitlines()
             if line[:4].strip() and "= $FF" in line]
    assert calls == [0xFF00, 0xFF03, 0xFF06, 0xFF09, 0xFF0C]
    base = 0x10000 - len(rom)
    assert all(rom[a - base] == 0x4C for a in calls)
