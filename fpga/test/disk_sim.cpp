// Runs the simulated FPGA test image with a flash disk, and prints what it sends over serial.
//   disk_sim disk.bin "expected text" ["typed text" "expected text"]...
// "-" instead of a disk means the flash data line is stuck high. In the typed text, / is the Enter key.
// Exit status 0 = every expected text arrived, in order. Run with test/run_disk.sh.
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>
#include "Vcoop128_fpga_full_harness.h"
#include "verilated.h"

const double BIT = 27e6 / 115200;       // in sys_clk cycles
const uint64_t LIMIT = 27000000;        // 1 second for each expected text
const uint64_t KEY_GAP = 27000 * 2;     // 2 ms between typed characters

int main(int argc, char **argv) {
    if (argc < 3 || argc % 2 == 0) {
        fprintf(stderr, "usage: %s disk.bin|- \"expected text\" [\"typed text\" \"expected text\"]...\n", argv[0]);
        return 2;
    }
    std::string name = argv[1], want = argv[2], got, typing;
    std::ifstream file(name, std::ios::binary);
    std::vector<uint8_t> disk((std::istreambuf_iterator<char>(file)), {});
    if (name != "-" && disk.empty()) { fprintf(stderr, "can't read %s\n", argv[1]); return 2; }

    Vcoop128_fpga_full_harness top;
    top.uart_rx = 1;
    top.sys_rst_n = 0;
    top.flash_miso = 1;
    bool flash_clk = false;
    uint32_t command = 0;               // the read command and address
    size_t clocks = 0;                  // flash_clk rises since the chip was selected
    int bits = -1, byte = 0;
    double sample = 0;
    int step = 2;                       // the argument that is expected now
    size_t from = 0;                    // where in `got` to look for it
    uint64_t deadline = LIMIT, key_start = 0;
    bool failed = false;
    for (uint64_t t = 0;; t++) {
        size_t found = got.find(want, from);
        if (found != std::string::npos) {
            if (step + 2 >= argc) break;
            from = found + want.size();
            typing = argv[step + 1];
            step += 2;
            want = argv[step];
            key_start = t + KEY_GAP;
            deadline = t + LIMIT;
        }
        if (t >= deadline) { failed = true; break; }

        // The keyboard: one character at a time, as a start bit, 8 data bits and a stop bit
        if (!typing.empty() && t >= key_start) {
            int bit = int((t - key_start) / BIT);
            int key = typing[0] == '/' ? 13 : typing[0];
            top.uart_rx = (key << 1 | 1 << 9) >> bit & 1;
            if (bit > 9) {
                top.uart_rx = 1;
                typing.erase(0, 1);
                key_start = t + KEY_GAP;
            }
        }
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
    printf("\n%s: \"%s\"\n", failed ? "FAIL, never sent" : "ok", want.c_str());
    return failed ? 1 : 0;
}
