// Runs the whole FPGA test image with Verilator, prints what it sends over the UART, and stops
// after the self-test's RESULT line. Exit status 0 = PASS. Usage: see fpga/README.md.
#include <cstdint>
#include <cstdio>
#include <string>
#include "Vcoop128_fpga_full_harness.h"
#include "verilated.h"

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    Vcoop128_fpga_full_harness top;
    const int BIT = 27000000 / 115200;          // sys_clk cycles per UART bit
    const uint64_t LIMIT = 27000000ull * 600;   // give up after 10 minutes of board time
    top.uart_rx = 1;
    top.sys_rst_n = 0;

    std::string line;
    int wait = 0, bits = -1, byte = 0;          // UART receiver: bits < 0 = waiting for a start bit
    uint64_t t = 0;
    for (; t < LIMIT; t++) {
        if (t == 20) top.sys_rst_n = 1;
        top.sys_clk = 1; top.eval();
        top.sys_clk = 0; top.eval();
        if (bits < 0) {
            if (!top.uart_tx) { bits = 0; byte = 0; wait = BIT + BIT / 2; }
        } else if (--wait == 0) {
            wait = BIT;
            if (bits < 8) {
                byte |= top.uart_tx << bits++;
            } else {
                bits = -1;                      // middle of the stop bit
                if (byte == 0) continue;        // the UART sends one empty byte at power-up
                putchar(byte); fflush(stdout);
                if (byte == '\n') {
                    if (line.rfind("RESULT:", 0) == 0) break;
                    line.clear();
                } else {
                    line += (char)byte;
                }
            }
        }
    }
    fprintf(stderr, "simulated %.1f s of board time\n", t / 27e6);
    return line.rfind("RESULT: PASS", 0) == 0 ? 0 : 1;
}
