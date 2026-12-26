"""Build ../programs/selftest.asm: every program in test/asm_tests/ in one self-checking ROM.

Usage: python3 fpga/selftest/gen_selftest.py

The test programs are written for a ROM at $C000 each and RAM up to $7FFF. The FPGA test image
has one 32 KB ROM and 16 KB of RAM, so this script:

* moves the programs so that they fit side by side. The code at $C000 can go anywhere (in a
  few programs, only by whole pages). Blocks
  placed with a further .org keep their offset within a page, because some of them test page
  crossing; the ones whose address is also written as a number in the program are not moved.
* moves the few RAM addresses above $3FFF down (see to_fpga_ram).
* ends each program with JMP selftest_done instead of a loop, and routes BRK to its handler.

The expected RAM contents come from running each moved program on the reference model
(sim6502.py). They are checked against the test's own .json: only the moved RAM addresses, and
code addresses that the program pushed or stored, may differ.
"""
import glob
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
TESTS = os.path.join(ROOT, "test", "asm_tests")
RUNNER = os.path.join(HERE, "runner.asm")
OUTPUT = os.path.join(HERE, "..", "programs", "selftest.asm")
sys.path.insert(0, os.path.join(TESTS, "tools"))
import sim6502 as S  # noqa: E402

RAM_END = 0x4000
ROM_START, ROM_END = 0x8000, 0xFFFA
RUNNER_SPACE = 0x500            # reserved at ROM_START for runner.asm and the strings below
RUNNER_PAGES = range(0x38, 0x3B)
SHADOW = 0x38                   # pages $00 and $01 are checked in the copy at $3800
MAIN = 0xC000
PARK = 0xFFF0                   # stands in for selftest_done while a program is on its own


class GenError(Exception):
    pass


# ---------------------------------------------------------------- one test program

def to_fpga_ram(name, text):
    """Move the RAM addresses above $3FFF: $7FFF (top of RAM) -> $3FFF, $5040 -> $1040."""
    text = text.replace("$7FFF", "$3FFF").replace("$5040", "$1040")
    if name.endswith(("_ind_x", "_ind_y")):       # the same addresses, stored as pointers
        text = re.sub(r"lda #\$7F(\s+sta \$81\n)", r"lda #$3F\1", text)
    if name.endswith("_ind_x"):
        text = re.sub(r"lda #\$50(\s+sta \$0100\n)", r"lda #$10\1", text)
    return text


def json_to_fpga_ram(name, ram):
    """The same move, applied to the expected RAM of the original test."""
    out = {{0x7FFF: 0x3FFF, 0x5040: 0x1040}.get(a, a): v for a, v in ram.items()}
    if name.endswith(("_ind_x", "_ind_y")) and out.get(0x81) == 0x7F:
        out[0x81] = 0x3F
    if name.endswith("_ind_x") and out.get(0x0100) == 0x50:
        out[0x0100] = 0x10
    return out


class Program:
    def __init__(self, path):
        self.name = os.path.splitext(os.path.basename(path))[0]
        self.path = path
        with open(path) as f:
            text = f.read()
        with open(os.path.splitext(path)[0] + ".json") as f:
            self.json = {int(a, 16): int(v, 16) for a, v in json.load(f).items()}
        self.targets = S.target_ops(path)

        # Split into blocks at each .org, without comments and blank lines
        self.blocks = []                          # [original address, [lines]]
        for line in to_fpga_ram(self.name, text).splitlines():
            line = line.split(";", 1)[0].rstrip()
            org = re.fullmatch(r"\s+\.org\s+\$([0-9A-F]{4})", line)
            if org:
                self.blocks.append([int(org.group(1), 16), []])
            elif line:
                self.blocks[-1][1].append(line)
        address, vectors = self.blocks.pop()
        if address != 0xFFFA or self.blocks[0][0] != MAIN:
            raise GenError(f"{self.name}: expected code at $C000 first and the vectors last")
        self.handler = vectors[2].split()[1]

        ends = 0
        for _, lines in self.blocks:
            for i, line in enumerate(lines):
                if line.split() == ["jmp", "done"] and i and lines[i - 1] == "done:":
                    lines[i] = "        jmp selftest_done"
                    ends += 1
        if ends != 1:
            raise GenError(f"{self.name}: expected one 'done: jmp done' loop")

        self.moves = [0] * len(self.blocks)
        image, _ = S.assemble(self.source(self.moves), is_text=True)
        self.sizes = []
        starts = [a for a, _ in self.blocks] + [0xFFF0]
        for start, following in zip(starts, starts[1:]):
            self.sizes.append(max(a for a in image if start <= a < following) + 1 - start)
        # A program that leaves half of a code address in RAM must keep its offset within a page:
        # the other half is needed to recognise the address and check it.
        rest = [0] * (len(self.blocks) - 1)
        self.align = 1 if self.works([0x0123] + rest) else 0x100
        self.fixed = len(self.blocks) > 1 and not self.works([0] + [0x1000] * (len(self.blocks) - 1))

    def source(self, moves):
        """The program on its own at its moved addresses, for the reference model."""
        out = []
        for (address, lines), move in zip(self.blocks, moves):
            out += [f" .org ${address + move:04X}"] + lines
        out += [f" .org ${PARK:04X}", "selftest_done:", " jmp selftest_done",
                " .org $FFFA", " .word selftest_done", " .word reset", f" .word {self.handler}"]
        return "\n".join(out)

    def run(self, moves):
        """(final RAM, pages written) on the reference model."""
        image, _ = S.assemble(self.source(moves), is_text=True)
        cpu = S.CPU(image).run()
        ram = S.ram(cpu)
        written = {address >> 8 for _, address, _, _ in cpu.trace}
        if any(page >= RAM_END >> 8 or page in RUNNER_PAGES for page in written):
            raise GenError(f"{self.name}: writes outside the RAM that tests may use on the FPGA")
        return ram, written

    def moved(self, address, moves):
        """Where a code address ended up, or None if it is not one of this program's."""
        for (start, _), size, move in zip(self.blocks, self.sizes, moves):
            if start <= address <= start + size:
                return address + move
        return None

    def explained(self, ram, moves):
        """True if `ram` is the test's .json, allowing for the moves."""
        want = json_to_fpga_ram(self.name, self.json)
        for a in set(want) | set(ram):
            if want.get(a, 0) == ram.get(a, 0):
                continue
            # A code address, pushed or stored as a pointer: low byte first (the stack wraps)
            page = a & 0xFF00
            def word(m, low):
                return m.get(low, 0) | m.get(page | (low + 1) & 0xFF, 0) << 8
            if any(self.moved(word(want, low), moves) == word(ram, low)
                   for low in (a, page | (a - 1) & 0xFF)):
                continue
            # The high byte of a pushed one whose low byte was overwritten: the page must match a move
            if a >> 8 == 1 and any(move & 0xFF == 0 and start >> 8 <= want.get(a, 0) <= start + size >> 8
                                   and ram.get(a, 0) == want.get(a, 0) + (move >> 8)
                                   for (start, _), size, move in zip(self.blocks, self.sizes, moves)):
                continue
            return False
        return True

    def works(self, moves):
        try:
            return self.explained(self.run(moves)[0], moves)
        except (GenError, RuntimeError, SystemExit):
            return False

    def finish(self):
        """Fill in the results for the final addresses."""
        self.expected, written = self.run(self.moves)
        if not self.explained(self.expected, self.moves):
            raise GenError(f"{self.name}: result differs from {self.name}.json after moving it")
        self.pages = sorted(written - {0, 1})

    def label(self, name):
        return f"{self.name}__{name}"

    def output(self):
        """[(address, size, [lines])] with labels made unique."""
        labels = {m.group(1) for _, lines in self.blocks for line in lines
                  for m in [re.match(r"(\w+):", line)] if m}
        names = re.compile(r"(?<![$\w])(" + "|".join(sorted(labels, key=len, reverse=True)) + r")\b")
        for (address, lines), size, move in zip(self.blocks, self.sizes, self.moves):
            yield address + move, size, [names.sub(lambda m: self.label(m.group(1)), l) for l in lines]


# ---------------------------------------------------------------- layout

class Rom:
    def __init__(self):
        self.used = bytearray(0x10000)
        self.take(ROM_START, RUNNER_SPACE)

    def free(self, address, size):
        return address >= ROM_START and address + size <= ROM_END and not any(self.used[address:address + size])

    def take(self, address, size):
        if not self.free(address, size):
            raise GenError(f"no room for {size} bytes at ${address:04X}")
        self.used[address:address + size] = b"\1" * size

    def place(self, size, align=1):
        """The first gap of `size` bytes at a multiple of `align`."""
        at = ROM_START
        while at + size <= ROM_END:
            last = self.used.rfind(1, at, at + size)
            if last < 0:
                self.take(at, size)
                return at
            at = -(-(last + 1) // align) * align
        raise GenError(f"the ROM is full: no gap of {size} bytes")


def lay_out(programs, rom):
    """Place the blocks that follow the first one in each program.

    Several tests have near-identical blocks at the same offset within a page. They must not end
    up in neighbouring pages: a CPU that branches to the wrong page would land in the matching
    code of another test, and pass."""
    starts = set()

    def fits(address, size):
        return rom.free(address, size) and not {address - 0x100, address + 0x100} & starts

    extra = [p for p in programs if len(p.blocks) > 1]
    for p in sorted(extra, key=lambda p: not p.fixed):          # the fixed ones first
        rest = list(zip([a for a, _ in p.blocks], p.sizes))[1:]
        moves = [0] if p.fixed else range(-0x4000, 0x4000, 0x100)
        move = next((m for m in moves if all(fits(a + m, s) for a, s in rest)), None)
        if move is None:
            raise GenError(f"{p.name}: no room for its .org blocks")
        for a, s in rest:
            rom.take(a + move, s)
        starts.update(a + move for a, _ in rest)
        p.moves[1:] = [move] * len(rest)


def table_lines(p):
    def rows(values, per_row=12):
        for i in range(0, len(values), per_row):
            yield "        .byte " + ",".join(f"${v:02X}" for v in values[i:i + per_row])

    data = []
    for a, v in sorted(p.expected.items()):
        data += [(a >> 8) + (SHADOW if a < 0x200 else 0), a & 0xFF, v]
    pages = [SHADOW, SHADOW + 1] + p.pages
    size = len(p.name) + 1 + 4 + len(data) + 1 + len(pages) + 1
    return size, [f'        .byte "{p.name}",0',
                  f"        .word {p.label('reset')},{p.label(p.handler)}",
                  *rows(data + [0]), *rows(pages + [0])]


def load_programs():
    return [Program(path) for path in sorted(glob.glob(os.path.join(TESTS, "*.asm")))]


def generate(programs):
    count = len(programs)
    if not 0 < count < 256:
        raise GenError(f"{count} tests: the runner counts them in one byte")
    rom = Rom()
    lay_out(programs, rom)

    # The table is one run of bytes, so it goes in before the small pieces
    for p in programs:
        p.finish()                                  # sizes only: the addresses are not final yet
    table_size = sum(table_lines(p)[0] for p in programs) + 1
    # Code addresses are part of the expected data. One of their bytes can be $00, which takes
    # no entry, so leave room for a few more entries than counted here.
    table_at = rom.place(table_size + 60)
    for p in sorted(programs, key=lambda p: (-p.align, -p.sizes[0])):
        p.moves[0] = rom.place(p.sizes[0], p.align) - MAIN
        p.finish()

    pieces = [(at, [f"; {p.name}"] + lines) for p in programs for at, _, lines in p.output()]
    table, final_size = ["table:"], 1
    for p in programs:
        size, lines = table_lines(p)
        final_size += size
        table += lines
    if final_size > table_size + 60:
        raise GenError("the table outgrew the space kept for it")
    pieces.append((table_at, table + ["        .byte 0"]))

    with open(RUNNER) as f:
        runner = f.read().rstrip().splitlines()
    out = ["; Generated by fpga/selftest/gen_selftest.py: do not edit.",
           f"; Runs the {count} programs of test/asm_tests/ and reports over the UART.",
           "; See fpga/README.md.", "",
           f"        .org ${ROM_START:04X}", *runner,
           "msg_of:", f'        .byte "/{count} ", 0',
           "msg_pass:", f'        .byte "RESULT: PASS, all {count} tests passed", 13, 10, 0',
           "msg_failed:", f'        .byte " of {count} tests failed", 13, 10, 0']
    for at, lines in sorted(pieces):
        out += ["", f"        .org ${at:04X}", *lines]
    out += ["", "        .org $FFFA", "        .word nmi_entry", "        .word reset", "        .word brk_entry"]
    return "\n".join(out) + "\n"


def main():
    programs = load_programs()
    text = generate(programs)
    with open(OUTPUT, "w") as f:
        f.write(text)
    print(f"wrote {os.path.relpath(OUTPUT)}: {len(programs)} tests")


if __name__ == "__main__":
    try:
        main()
    except GenError as e:
        sys.exit(f"error: {e}")
