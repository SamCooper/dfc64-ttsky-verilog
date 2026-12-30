"""Tests of the flash reader, src/reg_flash.v, on its own. They implement flash.feature.

Run with:  fpga/test/run_flash.sh
"""

import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge, Timer
from cocotb.utils import get_sim_time

from flash_chip import FlashChip

ADDR, CMD, STATUS, UNLOCK, BUFFER = 0x9060, 0x9063, 0x9064, 0x9065, 0x9300
BUSY, FAILED = 0x80, 0x40
READ = 1

SYS_CLK_NS = 37.036             # 27 MHz
SPEEDS = [26, 4]                # sys_clk cycles in a CPU clock: the test image now, and the fastest planned
READ_LIMIT_NS = 1_000_000

random.seed(64)
DISK = random.randbytes(4 * 1024 * 1024)


class Cpu:
    """Drives the module as the CPU does: everything changes just after clk rises, and data
    is taken at the next rise."""

    def __init__(self, dut, divide):
        self.dut, self.divide = dut, divide

    async def run_clock(self):
        # clk is made from sys_clk, as in the harness
        while True:
            for level in (1, 0):
                self.dut.clk.value = level
                for _ in range(self.divide // 2):
                    await RisingEdge(self.dut.sys_clk)

    def _idle(self):
        self.dut.mem_read_n.value = 1
        self.dut.mem_write_n.value = 1
        self.dut.value_in.value = random.randrange(256)

    async def reset(self):
        self._idle()
        self.dut.address.value = 0
        self.dut.rst_n.value = 0
        for _ in range(3):
            await FallingEdge(self.dut.clk)
        self.dut.rst_n.value = 1
        await RisingEdge(self.dut.clk)

    async def wait(self, clocks):
        for _ in range(clocks):
            await RisingEdge(self.dut.clk)

    async def write(self, address, value):
        self.dut.address.value = address
        self.dut.value_in.value = value
        self.dut.mem_write_n.value = 0
        await RisingEdge(self.dut.clk)
        self._idle()

    async def read(self, address):
        self.dut.address.value = address
        self.dut.mem_read_n.value = 0
        await FallingEdge(self.dut.clk)
        # Sample one sys_clk before clk rises again, when the CPU needs it to be ready
        for _ in range(self.divide // 2 - 1):
            await RisingEdge(self.dut.sys_clk)
        await ReadOnly()
        value = self.dut.value_out.value
        await RisingEdge(self.dut.clk)
        self._idle()
        assert value.is_resolvable, f"${address:04X} read as {value}"
        return int(value)

    async def set_address(self, address):
        for i in range(3):
            await self.write(ADDR + i, address >> 8 * i & 0xFF)

    async def get_address(self):
        return sum([await self.read(ADDR + i) << 8 * i for i in range(3)])

    async def start(self, command=READ):
        """Give a command and check that busy is set in time."""
        await self.write(CMD, command)
        await self.wait(2)
        status = await self.read(STATUS)
        assert status & BUSY, f"FLASH_STATUS was ${status:02X}, not busy, after the read command"

    async def finish(self):
        """Wait for the command to finish. Returns the last FLASH_STATUS."""
        start = get_sim_time("ns")
        while (status := await self.read(STATUS)) & BUSY:
            assert get_sim_time("ns") - start < READ_LIMIT_NS, "still busy after 1 ms"
        return status

    async def check_buffer(self, address):
        """The buffer holds the 256 bytes of the disk at `address`."""
        got = bytes([await self.read(BUFFER + i) for i in range(256)])
        want = DISK[address:address + 256]
        wrong = [i for i in range(256) if got[i] != want[i]]
        assert not wrong, (f"{len(wrong)} wrong bytes for flash ${address:06X}; the first is "
                           f"${BUFFER + wrong[0]:04X}: want {want[wrong[0]]:02X}, got {got[wrong[0]]:02X}")


async def start_up(dut, divide):
    cocotb.start_soon(Clock(dut.sys_clk, SYS_CLK_NS, unit="ns").start())
    chip, cpu = FlashChip(dut, DISK), Cpu(dut, divide)
    cocotb.start_soon(cpu.run_clock())
    await cpu.reset()
    return chip, cpu


async def quiet(chip, cpu):
    """Let anything that was wrongly started show itself, then check the signals sent so far."""
    await Timer(5, "us")
    await RisingEdge(cpu.dut.clk)
    assert not chip.errors, "flash signals: " + "; ".join(chip.errors[:3])


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def reset(dut):
    chip, cpu = await start_up(dut, SPEEDS[0])
    assert await cpu.get_address() == 0
    assert await cpu.read(STATUS) == 0
    assert dut.flash_cs_n.value == 1
    await quiet(chip, cpu)
    assert chip.commands == []


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def address_registers(dut):
    chip, cpu = await start_up(dut, SPEEDS[0])
    for address in (0x123456, 0x2ACBD7, 0x000000):
        await cpu.set_address(address)
        assert await cpu.get_address() == address
    await quiet(chip, cpu)
    assert chip.commands == []


@cocotb.test(timeout_time=20, timeout_unit="ms")
@cocotb.parametrize(divide=SPEEDS)
async def read_block(dut, divide):
    chip, cpu = await start_up(dut, divide)
    for address in (0x000000, 0x001000, 0x2AB500, 0x3FFF00):
        await cpu.set_address(address)
        await cpu.start()
        assert await cpu.finish() == 0
        await cpu.check_buffer(address)
    await quiet(chip, cpu)
    assert chip.reads == [0x000000, 0x001000, 0x2AB500, 0x3FFF00]


@cocotb.test(timeout_time=20, timeout_unit="ms")
@cocotb.parametrize(divide=SPEEDS)
async def consecutive_blocks(dut, divide):
    chip, cpu = await start_up(dut, divide)
    await cpu.set_address(0x12FE00)
    for address in (0x12FE00, 0x12FF00, 0x130000):
        await cpu.start()
        await cpu.finish()
        assert await cpu.get_address() == address + 256
        await cpu.check_buffer(address)
    await quiet(chip, cpu)


@cocotb.test(timeout_time=10, timeout_unit="ms")
async def low_address_byte_is_ignored(dut):
    chip, cpu = await start_up(dut, SPEEDS[0])
    await cpu.set_address(0x0456A7)
    await cpu.start()
    await cpu.finish()
    await cpu.check_buffer(0x045600)
    assert await cpu.get_address() >> 8 == 0x0457
    await quiet(chip, cpu)


@cocotb.test(timeout_time=10, timeout_unit="ms")
@cocotb.parametrize(divide=SPEEDS)
async def command_while_busy(dut, divide):
    chip, cpu = await start_up(dut, divide)
    await cpu.set_address(0x070000)
    await cpu.start()
    await cpu.write(CMD, READ)
    assert await cpu.finish() == 0
    await quiet(chip, cpu)
    assert chip.reads == [0x070000]
    assert await cpu.get_address() == 0x070100
    await cpu.check_buffer(0x070000)


@cocotb.test(timeout_time=20, timeout_unit="ms")
async def other_commands_fail(dut):
    chip, cpu = await start_up(dut, SPEEDS[0])
    await cpu.set_address(0x005000)
    for command in (2, 3, 4, 0, 5, 0x81, 0xFF):
        await cpu.write(UNLOCK, 0xA5)
        await cpu.write(CMD, command)
        await cpu.wait(2)
        assert await cpu.finish() & FAILED, f"command {command} didn't set the failed bit"
        await quiet(chip, cpu)
        assert chip.commands == [], f"command {command} sent something to the flash chip"
        assert await cpu.get_address() == 0x005000
        await cpu.start()
        assert await cpu.finish() == 0, "a good read didn't clear the failed bit"
        await cpu.check_buffer(0x005000)
        chip.commands.clear()
        await cpu.set_address(0x005000)
    await quiet(chip, cpu)


@cocotb.test(timeout_time=20, timeout_unit="ms")
async def buffer_keeps_its_contents(dut):
    chip, cpu = await start_up(dut, SPEEDS[0])
    await cpu.set_address(0x3C0000)
    await cpu.start()
    await cpu.finish()
    for offset in random.sample(range(256), 256) + [7, 7, 7]:
        assert await cpu.read(BUFFER + offset) == DISK[0x3C0000 + offset]
        assert await cpu.read(STATUS) == 0
        await cpu.read(CMD)
    assert await cpu.get_address() == 0x3C0100
    await cpu.check_buffer(0x3C0000)
    await quiet(chip, cpu)
    assert len(chip.commands) == 1


@cocotb.test(timeout_time=20, timeout_unit="ms")
async def sharing_the_bus(dut):
    chip, cpu = await start_up(dut, SPEEDS[0])
    await cpu.set_address(0x3D0000)
    await cpu.start()
    await cpu.finish()
    # The same low bits as its own registers and buffer, and the edges of its areas
    others = [page | low for page in (0x0000, 0x0300, 0x1000, 0x9000, 0x9100, 0x9200, 0x9400, 0x9800, 0xD000, 0xD300)
              for low in (0x60, 0x61, 0x62, 0x63, 0x64)] + [0x905F, 0x9070, 0x9074, 0x9020, 0x92FF, 0x9400]
    others = [a for a in others if not 0x9060 <= a <= 0x906F]
    for address in others:
        assert await cpu.read(address) == 0, f"answered a read of ${address:04X}"
        await cpu.write(address, READ)
    # Nor may it drive the bus when nothing is being read
    for address in (ADDR + 2, BUFFER + 1):
        dut.address.value = address
        await FallingEdge(dut.clk)
        assert dut.value_out.value == 0, "drove the bus while mem_read_n was high"
        await RisingEdge(dut.clk)
    await quiet(chip, cpu)
    assert len(chip.commands) == 1, "a write to another address started a command"
    assert await cpu.get_address() == 0x3D0100
    await cpu.check_buffer(0x3D0000)


@cocotb.test(timeout_time=20, timeout_unit="ms")
@cocotb.parametrize(divide=SPEEDS)
async def reset_during_a_read(dut, divide):
    chip, cpu = await start_up(dut, divide)
    for microseconds in (1, 20, 90):
        await cpu.set_address(0x2A0000)
        await cpu.start()
        await Timer(microseconds, "us")
        await RisingEdge(dut.clk)
        chip.errors.clear()
        await cpu.reset()
        await cpu.wait(3)
        assert dut.flash_cs_n.value == 1, "the flash chip was still selected after reset"
        chip.errors.clear()             # being cut off part way through a command is fine here
        assert await cpu.read(STATUS) == 0
        assert await cpu.get_address() == 0
        await cpu.set_address(0x2B0000)
        await cpu.start()
        assert await cpu.finish() == 0
        await cpu.check_buffer(0x2B0000)
        await quiet(chip, cpu)
