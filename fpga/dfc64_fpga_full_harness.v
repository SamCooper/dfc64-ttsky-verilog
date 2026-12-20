`default_nettype none

module dfc64_fpga_full_harness (
    input sys_clk,          // clk input
    input sys_rst_n,        // reset input
    output uart_tx,
    input uart_rx,
    output reg [5:0] led    // 6 LEDS pin
);
    reg [23:0] counter;

    reg       clk;
    reg       rst_n;
    reg [7:0] ui_in;
    reg [7:0] uo_out;
    reg [7:0] uio_in;
    reg [7:0] uio_out;
    reg [7:0] uio_oe;

    wire [15:0] addr;
    wire ahe_inc;
    wire ale_set_n;
    wire ahe_set_n;
    wire ai_set;
    wire zp_clr_set_n;
    wire mwe_set_n;
    wire mre_set_n;

    assign zp_clr_set_n = uo_out[5]; // ZP_CLR_n  -> SR_n of the upper counters
    assign mre_set_n = uo_out[4]; // MEM_OE_n  -> memory OE_n
    assign mwe_set_n = uo_out[3]; // MEM_WE_n  -> memory WE_n
    assign ai_set = uo_out[2]; // ADDR_INC  -> CEP of the counters (active-high)
    assign ahe_set_n = uo_out[1]; // LOAD_H_n  -> PE_n of the upper counters
    assign ale_set_n = uo_out[0]; // LOAD_L_n  -> PE_n of the lower counters

    assign led = uo_out[5:0];

    uart_loopback uart(
        .clk(sys_clk),
        .uart_tx(uart_tx),
        .uart_rx(uart_rx)
    );
    // The pins match the inputs of the off-chip 74HC163s and the memory (active-low where
    // the chip pin is active-low); inside the CPU every strobe is active-high.
    // assign uo_out = {2'b0,
    //                  ~zp_clr_set,   // [5] ZP_CLR_n  -> SR_n of the upper counters
    //                  ~mre_set,      // [4] MEM_OE_n  -> memory OE_n
    //                  ~mwe_set,      // [3] MEM_WE_n  -> memory WE_n
    //                  ai_set,        // [2] ADDR_INC  -> CEP of the counters (active-high)
    //                  ~ahe_set,      // [1] LOAD_H_n  -> PE_n of the upper counters
    //                  ~ale_set};     // [0] LOAD_L_n  -> PE_n of the lower counters

    latch ale (
        .clk(clk),
        .rst_n(sys_rst_n),
        .load_n(ale_set_n),
        .inc(ai_set),
        .value_in(uio_out),
        .address(addr[7:0]),
        .tc(ahe_inc)
    );

    latch ahe (
        .clk(clk),
        .rst_n(zp_clr_set_n),
        .load_n(ahe_set_n),
        .inc(ahe_inc),
        .value_in(uio_out),
        .address(addr[15:8]),
        .tc()
    );

    ram system_ram (
        .clk(clk),
        .mem_read_n(mre_set_n),
        .mem_write_n(mwe_set_n),
        .address(addr[14:0]),
        .value_in(uio_out),
        .value_out(uio_in)
    );

    tt_um_samcooper_dfc64 user_project (
      .ui_in(ui_in),
      .uo_out(uo_out),
      .uio_in(uio_in),
      .uio_out(uio_out),
      .uio_oe(uio_oe),
      .ena(1'b1),
      .clk(clk),
      .rst_n(rst_n)
  );

    initial begin
        clk = 0;
        rst_n = 0;
    end

    always @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            counter <= 24'd0;
            clk <= 0;
            rst_n <= 0;
        end
        else if (counter < 24'd1349_9999)       // 0.5s delay
            counter <= counter + 1'b1;
        else begin
            counter <= 24'd0;
            clk <= ~clk;
            rst_n <= 1;
        end
    end

endmodule
