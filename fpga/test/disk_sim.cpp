// Runs the simulated FPGA test image with a flash disk, and prints what it sends over serial.
//   disk_sim disk.bin "expected text"      # "-" instead of a disk: the flash data line stuck high
// Exit status 0 = the expected text arrived. Run with test/run_disk.sh.
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>
#include "Vdfc64_fpga_full_harness.h"
#include "verilated.h"

const double BIT = 27e6 / 115200;       // in sys_clk cycles
const uint64_t LIMIT = 27000000 / 2;    // half a second

int main(int argc, char **argv) {
    if (argc != 3) { fprintf(stderr, "usage: %s disk.bin|- \"expected text\"\n", argv[0]); return 2; }
    std::string name = argv[1], want = argv[2], got;
    std::ifstream file(name, std::ios::binary);
    std::vector<uint8_t> disk((std::istreambuf_iterator<char>(file)), {});
    if (name != "-" && disk.empty()) { fprintf(stderr, "can't read %s\n", argv[1]); return 2; }

    Vdfc64_fpga_full_harness top;
    top.uart_rx = 1;
    top.sys_rst_n = 0;
    top.flash_miso = 1;
    bool flash_clk = false;
    uint32_t command = 0;               // the read command and address
    size_t clocks = 0;                  // flash_clk rises since the chip was selected
    int bits = -1, byte = 0;
    double sample = 0;
    for (uint64_t t = 0; t < LIMIT && got.find(want) == std::string::npos; t++) {
        if (t == 200) top.sys_rst_n = 1;
        top.sys_clk = 1; top.eval();
        top.sys_clk = 0; top.eval();

        // Flash chip: it samples as flash_clk rises, and puts out the next bit as it falls
        if (top.flash_cs_n) {
            clocks = 0;
            top.flash_miso = 1;
        } else if (top.flash_clk && !flash_clk) {
            if (clocks < 32) command = command << 1 | top.flash_mosi;
            if (++clocks == 32 && command >> 24 != 0x03) {
                printf("unexpected flash command %08X\n", command);
                return 1;
            }
        } else if (!top.flash_clk && flash_clk && clocks >= 32) {
            size_t address = (command & 0xFFFFFF) + (clocks - 32) / 8;
            uint8_t data = address < disk.size() ? disk[address] : 0xFF;
            top.flash_miso = data >> (7 - (clocks - 32) % 8) & 1;
        }
        flash_clk = top.flash_clk;

        if (bits < 0) {
            if (!top.uart_tx) { bits = byte = 0; sample = t + 1.5 * BIT; }
        } else if (t >= sample) {
            sample += BIT;
            if (bits < 8) byte |= top.uart_tx << bits++;
            else { bits = -1; got += char(byte); putchar(byte); }
        }
    }
    bool ok = got.find(want) != std::string::npos;
    printf("\n%s: \"%s\"\n", ok ? "ok" : "FAIL, never sent", want.c_str());
    return ok ? 0 : 1;
}
