// Types at programs/echo.asm on the simulated FPGA test image and checks what comes back.
// Run with test/run_uart.sh. Exit status 0 = every case passed.
#include <cstdint>
#include <cstdio>
#include <random>
#include <vector>
#include "Vcoop128_fpga_full_harness.h"
#include "verilated.h"

const double MS = 27000, BIT = 27e6 / 115200;    // in sys_clk cycles

struct Low { double from, to; };                 // times when the line into the FPGA is low

// One 8N1 character starting at `at`; `stop` = false sends a low (invalid) stop bit
void send(std::vector<Low> &line, double at, int byte, double bit, bool stop = true) {
    int frame = byte << 1 | stop << 9;
    for (int i = 0; i < 10; i++)
        if (!(frame >> i & 1)) line.push_back({at + i * bit, at + (i + 1) * bit});
}

bool run(const char *name, double baud_error, bool pairs, double glitch_us, bool bad_stop) {
    const int COUNT = 150;
    std::mt19937 random(7);
    std::vector<Low> line;
    std::vector<int> want, got;
    double bit = BIT / (1 + baud_error / 100), at = 5 * MS;
    for (int i = 0; i < COUNT; i++) {
        want.push_back(random() % 256);
        send(line, at, want.back(), bit);
        at += 10 * bit;
        if (pairs && i % 2 == 0) continue;       // the next character follows with no gap
        at += 2 * MS + random() % 2000;          // the CPU needs about 0.16 ms per character
        if (glitch_us && i % 5 == 4) { line.push_back({at, at + glitch_us * 27}); at += MS; }
        if (bad_stop && i % 5 == 4) { send(line, at, 0x55, bit, false); at += 2 * MS; }
    }

    Vcoop128_fpga_full_harness top;
    top.uart_rx = 1;
    top.sys_rst_n = 0;
    size_t next = 0;
    int bits = -1, byte = 0;
    double sample = 0;
    for (uint64_t t = 0; t < at + 2 * MS; t++) {
        if (t == 200) top.sys_rst_n = 1;
        while (next < line.size() && t >= line[next].to) next++;
        top.uart_rx = !(next < line.size() && t >= line[next].from);
        top.sys_clk = 1; top.eval();
        top.sys_clk = 0; top.eval();
        if (bits < 0) {
            if (!top.uart_tx) { bits = byte = 0; sample = t + 1.5 * BIT; }
        } else if (t >= sample) {
            sample += BIT;
            if (bits < 8) byte |= top.uart_tx << bits++;
            else { bits = -1; got.push_back(byte); }
        }
    }
    bool ok = got == want;
    printf("%-34s %s (sent %zu, echoed %zu)\n", name, ok ? "ok" : "FAIL", want.size(), got.size());
    return ok;
}

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    bool ok = true;
    ok &= run("nothing extra at power-up", 0, false, 0, false);
    ok &= run("pairs with no gap", 0, true, 0, false);
    ok &= run("sender 3% fast", 3, true, 0, false);
    ok &= run("sender 3% slow", -3, true, 0, false);
    ok &= run("1 us glitches ignored", 0, false, 1, false);
    ok &= run("3 us glitches ignored", 0, false, 3, false);
    ok &= run("bad stop bit rejected", 0, false, 0, true);
    return ok ? 0 : 1;
}
