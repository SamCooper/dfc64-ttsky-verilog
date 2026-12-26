"""Check selftest.asm on the 6502 reference model, with the FPGA's memory map.

Run with:  python -m pytest fpga/selftest
fpga/test/selftest_sim.cpp runs the same ROM on the real Verilog (see fpga/README.md).
"""
import os
import re
import subprocess
from concurrent.futures import ProcessPoolExecutor
from itertools import repeat

import pytest

import gen_selftest as G
from gen_selftest import S

VASM = os.environ.get("VASM") or os.path.join(G.ROOT, "tools", "vasm", "vasm6502_oldstyle")
STEPS = 4_000_000               # a good run takes about 1.3 million instructions


class Board(S.CPU):
    """The reference CPU on the FPGA's memory map. A fault can be injected into the test
    programs only, so that the runner itself keeps working and can report it."""

    def __init__(self, rom, programs=(), faults=None):
        super().__init__(rom)
        self.sent = bytearray()
        self.bad_access = []
        self.inject = {}                 # code address -> (faults, target opcodes)
        for p in programs:
            if (faults or {}).get(p.name):
                for address, size, _ in p.output():
                    for a in range(address, address + size):
                        self.inject[a] = ({faults[p.name]}, p.targets)

    def rd(self, a):
        a &= 0xFFFF
        if 0x4000 <= a < 0x8000:
            if a != 0x7F01:              # UART_BUSY: always ready
                self.bad_access.append(a)
            return 0
        return self.m[a]

    def wr(self, a, v):
        a &= 0xFFFF
        if self.f("no_write"):
            self.hit("no_write")
        elif a < G.RAM_END:
            self.m[a] = v & 0xFF
        elif a == 0x7F00:
            self.sent.append(v & 0xFF)
        else:
            self.bad_access.append(a)

    def step(self):
        self.faults, self.target = self.inject.get(self.pc, ((), ()))
        return super().step()

    def run(self, limit=STEPS):
        super().run(limit)
        return self.sent.decode("ascii")


@pytest.fixture(scope="module")
def programs():
    programs = G.load_programs()
    programs[0].text = G.generate(programs)
    return programs


@pytest.fixture(scope="module")
def rom(programs, tmp_path_factory):
    out = tmp_path_factory.mktemp("rom") / "selftest.bin"
    subprocess.run([VASM, "-quiet", "-Fbin", "-dotdir", "-o", out, G.OUTPUT], check=True)
    data = out.read_bytes()
    return {0x10000 - len(data) + i: b for i, b in enumerate(data)}


def results(text):
    """{test name: 'ok' or 'FAIL'}"""
    return dict(re.findall(r"^\d+/\d+ (\w+) (ok|FAIL)\r$", text, re.M))


def test_generated_file_is_up_to_date(programs):
    with open(G.OUTPUT) as f:
        assert f.read() == programs[0].text, "run python3 fpga/test/selftest/gen_selftest.py"


def test_every_asm_test_is_included_and_no_interrupt_test(programs):
    names = {p.name for p in programs}
    assert names == {f[:-4] for f in os.listdir(G.TESTS) if f.endswith(".asm")}
    assert not any(n.startswith(("irq_", "nmi_")) for n in names)
    covered = set().union(*(p.targets for p in programs))
    assert covered == set(S.TABLE), "every official opcode"


def test_good_cpu_passes(programs, rom):
    board = Board(rom)
    text = board.run()
    assert results(text) == {p.name: "ok" for p in programs}
    assert "stray writes ok\r\n" in text
    assert text.endswith(f"RESULT: PASS, all {len(programs)} tests passed\r\n")
    assert not board.bad_access, "the FPGA has no memory there"


def alone(program, rom, fault):
    """What the fault does: 'missed', 'caught' or 'hang' (or a crash)."""
    board = Board(rom, [program], {program.name: fault})
    board.pc = program.blocks[0][0] + program.moves[0]
    board.m[0x3A02:0x3A04] = bytes(brk_handler(program))      # v_brk, as the runner sets it
    start, size, _ = next(program.output())
    end = bytes(rom[start + size - 3 + i] for i in range(3))
    selftest_done = end[1] | end[2] << 8    # the program's first block ends with JMP selftest_done
    assert end[0] == 0x4C and selftest_done < G.ROM_START + G.RUNNER_SPACE
    done = False
    try:
        for _ in range(3000):
            board.step()
            if board.pc == selftest_done:
                done = True
                break
    except RuntimeError:
        return "hang"
    if not board.triggered:
        return None
    if not done:
        return "hang"
    ram = {a: v for a, v in enumerate(board.m[:G.RAM_END]) if v and a >> 8 not in G.RUNNER_PAGES}
    return "missed" if ram == program.expected else "caught"


def brk_handler(program):
    image, _ = S.assemble(program.source(program.moves), is_text=True)
    return image[0xFFFE], image[0xFFFF]


@pytest.fixture(scope="module")
def faults(programs, rom):
    """{test: {fault: outcome}} for every modelled fault that the test exercises."""
    return {p.name: {f: o for f in S.FAULTS for o in [alone(p, rom, f)] if o} for p in programs}


def test_every_fault_is_detectable(faults):
    # The model has no fault that affects PLP
    assert [t for t, fs in faults.items() if not fs] == ["plp"]
    missed = [(t, f) for t, fs in faults.items() for f, o in fs.items() if o == "missed"]
    assert not missed


def run_with(rom, programs, faults):
    return Board(rom, programs, faults).run()


def test_faults_are_reported(programs, rom, faults):
    """Run the whole ROM with a fault in many tests at once: exactly those must fail."""
    caught = {t: [f for f, o in fs.items() if o == "caught"] for t, fs in faults.items()}
    runs = [{t: fs[n] for t, fs in caught.items() if n < len(fs)}
            for n in range(max(map(len, caught.values())))]
    with ProcessPoolExecutor(max_workers=4) as pool:
        texts = list(pool.map(run_with, repeat(rom), repeat(programs), runs))
    for chosen, text in zip(runs, texts):
        assert {t for t, r in results(text).items() if r == "FAIL"} == set(chosen)
        assert f"RESULT: FAIL, {len(chosen)} of {len(programs)} tests failed\r\n" in text


def test_a_hang_shows_the_name_of_the_test(programs, rom, faults):
    test, fault = next((t, f) for t, fs in faults.items() for f, o in fs.items() if o == "hang")
    board = Board(rom, programs, {test: fault})
    with pytest.raises(RuntimeError):
        board.run(STEPS)
    assert re.search(rf"/\d+ {test} $", board.sent.decode("ascii"))


def test_wrong_bytes_are_listed(programs, rom):
    """One wrong byte in the zero page, one on the stack and one stray write elsewhere."""
    victim = next(p for p in programs if p.name == "nop")
    board = Board(rom)
    start = victim.blocks[0][0] + victim.moves[0]
    step = board.step

    def sabotage():
        if board.pc == start:
            board.m[0x0077], board.m[0x0123], board.m[0x3700] = 0x11, 0x22, 0x33
        return step()
    board.step = sabotage
    text = board.run()
    assert "nop FAIL\r\n  $0077 want 00 got 11\r\n  $0123 want 00 got 22\r\n" in text
    assert "stray writes FAIL\r\n  $3700 want 00 got 33\r\n" in text
    assert f"RESULT: FAIL, 1 of {len(programs)} tests failed\r\n" in text
