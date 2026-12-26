# build.sh asks for 27 MHz on every clock, but the CPU clock is only sys_clk / 110 (about 245 kHz).
# 10 MHz leaves plenty of margin. The synthesised name of the CPU clock net is ahe.clk.
create_clock -name cpu_clk -period 100 [get_nets {ahe.clk}]
