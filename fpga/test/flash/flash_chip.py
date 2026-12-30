"""Model of the Tang Nano 9K's SPI flash chip, for reading only.

Give it the four signals. It answers the read commands $03 and $0B from `memory`, and lists
everything it was sent in `commands`. Anything a real chip might not accept goes in `errors`,
which every test checks at the end.
"""

import cocotb
from cocotb.triggers import FallingEdge, First, RisingEdge, Timer, ValueChange
from cocotb.types import Logic
from cocotb.utils import get_sim_time

READ, FAST_READ, WAKE = 0x03, 0x0B, 0xAB
OUTPUT_DELAY = 8        # ns from flash_clk falling to flash_miso changing
SETUP, HOLD = 5, 5      # ns that flash_mosi must be steady before and after flash_clk rises
SELECT_SETUP = 10       # ns from flash_cs_n falling to the first flash_clk rise
DESELECT = 100          # ns that flash_cs_n must stay high between commands


def now():
    return get_sim_time("ns")


class FlashChip:
    def __init__(self, dut, memory):
        self.clk, self.cs_n = dut.flash_clk, dut.flash_cs_n
        self.mosi, self.miso = dut.flash_mosi, dut.flash_miso
        self.memory = memory
        self.commands = []      # (command, address) in order; the address is None if not complete
        self.errors = []
        self.mosi_changed = self.clk_rose = self.deselected = float("-inf")
        self.miso.value = Logic("Z")
        cocotb.start_soon(self._watch_mosi())
        cocotb.start_soon(self._run())

    def _error(self, text):
        self.errors.append(f"{now():.0f} ns: {text}")

    async def _watch_mosi(self):
        while True:
            await ValueChange(self.mosi)
            self.mosi_changed = now()
            if self.cs_n.value == 0 and now() - self.clk_rose < HOLD:
                self._error("flash_mosi changed as flash_clk rose; change it on the falling edge")

    async def _run(self):
        while True:
            if self.cs_n.value != 0:
                await FallingEdge(self.cs_n)
            if now() - self.deselected < DESELECT:
                self._error(f"flash_cs_n was high for less than {DESELECT} ns")
            await self._command(now())
            self.miso.value = Logic("Z")
            self.deselected = now()

    async def _command(self, selected):
        """One command, from flash_cs_n falling to it rising."""
        received = bits = 0
        header = 32             # bits before the data starts
        entry = None
        while True:
            await First(ValueChange(self.clk), RisingEdge(self.cs_n))
            if self.cs_n.value != 0:
                if bits < 8:
                    self._error(f"deselected after {bits} bits of a command")
                return

            if self.clk.value == 1:
                self.clk_rose = now()
                if bits == 0 and now() - selected < SELECT_SETUP:
                    self._error("flash_clk rose too soon after flash_cs_n fell")
                if bits < 32:
                    if not self.mosi.value.is_resolvable:
                        self._error("flash_mosi was not 0 or 1 when flash_clk rose")
                        received <<= 1
                    else:
                        received = received << 1 | int(self.mosi.value)
                    if now() - self.mosi_changed < SETUP:
                        self._error("flash_mosi changed just before flash_clk rose")
                bits += 1
                if bits == 8:
                    entry = len(self.commands)
                    self.commands.append((received, None))
                    if received not in (READ, FAST_READ, WAKE):
                        self._error(f"command ${received:02X} is not a read")
                    header = 40 if received == FAST_READ else 32
                elif bits == 32:
                    self.commands[entry] = (received >> 24, received & 0xFFFFFF)
            elif bits >= header and self.commands[entry][0] in (READ, FAST_READ):
                # flash_clk fell: put out the next bit, highest first
                byte, bit = divmod(bits - header, 8)
                address = (self.commands[entry][1] + byte) % len(self.memory)
                cocotb.start_soon(self._drive(self.memory[address] >> (7 - bit) & 1))

    async def _drive(self, bit):
        await Timer(OUTPUT_DELAY, "ns")
        if self.cs_n.value == 0:
            self.miso.value = bit

    @property
    def reads(self):
        """The address of every read command, in order."""
        return [address for command, address in self.commands if command in (READ, FAST_READ)]
