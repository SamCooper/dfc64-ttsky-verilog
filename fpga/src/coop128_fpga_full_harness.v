`default_nettype none

module coop128_fpga_full_harness #(
  parameter DIV_MAX = 25'd12       // CPU clock = 27 MHz / (2 * (DIV_MAX + 1)): 12 gives 1.04 MHz
) (
    input sys_clk,          // clk input
    input sys_rst_n,        // reset input
    output uart_tx,
    input uart_rx,
    output flash_clk,       // SPI flash chip, holding the disk
    output flash_cs_n,
    output flash_mosi,
    input flash_miso,
    output wire [5:0] led    // 6 LEDS pin
);
    wire clk;
    reg  clk_div = 1'b0;   // was: reg clk
    reg [7:0] ui_in = 8'b11111111;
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

    assign zp_clr_set_n = uo_out[5]; // ZP_CLR_n  -> clear the high address byte
    assign mre_set_n = uo_out[4]; // MEM_OE_n  -> memory output enable
    assign mwe_set_n = uo_out[3]; // MEM_WE_n  -> memory write enable
    assign ai_set = uo_out[2]; // ADDR_INC  -> increment the address (active-high)
    assign ahe_set_n = uo_out[1]; // LOAD_H_n  -> load the high address byte
    assign ale_set_n = uo_out[0]; // LOAD_L_n  -> load the low address byte

    localparam TICKS_PER_CLOCK_ZERO = 25'd0;
    
    reg [24:0] counter;

    // Dedicated register: nothing else may use clk_pre
    reg clk_pre = 1'b0;
    always @(posedge sys_clk) begin
        clk_pre <= clk_div;
    end
    BUFG cpu_clk_buf (.I(clk_pre), .O(clk));

    // Hold reset for the first few CPU clocks, release on the falling edge
    reg [2:0] rst_sync = 3'b000;
    always @(negedge clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            rst_sync <= 3'b000;
        end else begin
            rst_sync <= {rst_sync[1:0], 1'b1};
        end
    end
    wire rst_n = rst_sync[2];

    initial begin
        counter = TICKS_PER_CLOCK_ZERO;
        clk_div = 0;
    end

    always @(posedge sys_clk) begin
        if (counter < DIV_MAX)
            counter <= counter + 1'b1;
        else begin
            counter <= TICKS_PER_CLOCK_ZERO;
            clk_div <= ~clk_div;
        end
    end

    assign led[0] = sys_rst_n;
    assign led[5:1] = 5'b11111;

    latch ale (
        .clk(clk),
        .rst_n(rst_n),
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

    wire [7:0] ram_out;
    wire [7:0] rom_out;
    wire [7:0] uart_out;
    wire [7:0] timer_out;
    wire [7:0] flash_out;

    assign uio_in = ram_out | rom_out | uart_out | timer_out | flash_out;

    ram system_ram (
        .clk(clk),
        .mem_read_n(mre_set_n),
        .mem_write_n(mwe_set_n),
        .address(addr),
        .value_in(uio_out),
        .value_out(ram_out)
    );

    rom system_rom (
        .clk(clk),
        .mem_read_n(mre_set_n),
        .address(addr),
        .value_out(rom_out)
    );

    reg_uart system_uart(
        .sys_clk(sys_clk),
        .uart_tx(uart_tx),
        .uart_rx(uart_rx),
        .clk(clk),
        .mem_read_n(mre_set_n),
        .mem_write_n(mwe_set_n),
        .address(addr),
        .value_in(uio_out),
        .value_out(uart_out)
    );

    reg_timer system_timer (
        .clk(clk),
        .rst_n(rst_n),
        .mem_read_n(mre_set_n),
        .mem_write_n(mwe_set_n),
        .address(addr),
        .value_in(uio_out),
        .value_out(timer_out)
    );

    reg_flash system_flash (
        .sys_clk(sys_clk),
        .clk(clk),
        .rst_n(rst_n),
        .mem_read_n(mre_set_n),
        .mem_write_n(mwe_set_n),
        .address(addr),
        .value_in(uio_out),
        .value_out(flash_out),
        .flash_clk(flash_clk),
        .flash_cs_n(flash_cs_n),
        .flash_mosi(flash_mosi),
        .flash_miso(flash_miso)
    );

    tt_um_samcooper_s6502c user_project (
      .ui_in(ui_in),
      .uo_out(uo_out),
      .uio_in(uio_in),
      .uio_out(uio_out),
      .uio_oe(uio_oe),
      .ena(1'b1),
      .clk(clk),
      .rst_n(rst_n)
  );

endmodule
