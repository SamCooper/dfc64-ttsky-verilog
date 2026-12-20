`timescale 1ns/1ps

// Simulation stand-in for the Gowin buffer
module BUFG (input I, output O);
  assign O = I;
endmodule

module tb;
  reg sys_clk = 0, sys_rst_n = 0;
  always #18.518 sys_clk = ~sys_clk;        // 27 MHz

  dfc64_fpga_full_harness #(.DIV_MAX(3)) dut (
    .sys_clk   (sys_clk),
    .sys_rst_n (sys_rst_n)
    // add your UART RX pin here, tied to 1'b1 (idle)
  );

  initial begin
    $dumpfile("sim.fst");
    $dumpvars(0, tb);
    #400     sys_rst_n = 1;
    #1000000 $finish;                       // 1 ms, about 3,400 CPU cycles
  end

  // Arrays aren't dumped by default, so add the CPU registers
  genvar i;
  generate for (i = 0; i < 7; i = i + 1) begin : cpu_reg
    wire [7:0] value = dut.user_project.data_path.regfile.rf[i];
  end endgenerate
endmodule
