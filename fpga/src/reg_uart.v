module reg_uart (
    input sys_clk,
    output uart_tx,
    input uart_rx,
    input clk,
    input mem_read_n,
    input mem_write_n,
    input [15:0] address,
    input [7:0] value_in,
    output reg [7:0] value_out
);

    localparam REG_MASK  = 16'hFFF0;
    localparam SER_TX    = 16'h9020;
    localparam SER_BUSY  = 16'h9021;
    localparam SER_RX    = 16'h9022;
    localparam SER_READY = 16'h9023;

    reg [7:0] trans_out;
    reg       trans_en = 1'b1; // Active-LOW: must not start low, or a stray byte is sent

    wire recv_en;
    wire [7:0] recv_in;
    reg  recv_clr = 1'b0;

    reg [7:0] recv_reg;        // character waiting for the CPU (sys_clk)
    reg recv_flag = 1'b0;      // 1 = recv_reg holds an unread character (sys_clk)
    reg [1:0] recv_flag_s = 2'b00;  // recv_flag, synchronised to the CPU clock

    // uart_rx is not related to sys_clk, so synchronise it before use
    reg [1:0] rx_s = 2'b11;
    always @(posedge sys_clk) begin
        rx_s <= {rx_s[0], uart_rx};
    end

    reg [2:0] tx_s = 3'b111;
    always @(posedge sys_clk) begin
         tx_s <= {tx_s[1:0], trans_en};
    end
    wire tx_start_n = ~(tx_s[2] & ~tx_s[1]);   // low for one sys_clk

    wire rx_en = 1'b0;         // Active-LOW: 0 = receiver always enabled
    wire tx_busy;

    uart kbd_uart(
        .clk_50m(sys_clk),
        .data_in(trans_out),
        .Tx_en(tx_start_n),
        .Tx(uart_tx),
        .Tx_busy(tx_busy),
        .Rx(rx_s[1]),
        .Rx_en(rx_en),
        .ready(recv_en),
        .ready_clr(recv_clr),
        .data_out(recv_in)
    );

    // The CPU side flips recv_taken when it reads a character. A level change
    // crosses safely between the clocks, however different their speeds are.
    wire recv_read = !mem_read_n && address == SER_RX;
    reg recv_reading = 1'b0;
    reg recv_taken = 1'b0;
    reg [2:0] recv_taken_s = 3'b000;

    // Move a character from the receiver to recv_reg only when recv_reg is free.
    // Until then it waits in the receiver, so two characters can be held.
    always @(posedge sys_clk) begin
        recv_taken_s <= {recv_taken_s[1:0], recv_taken};
        recv_clr <= 0;

        if (recv_taken_s[2] != recv_taken_s[1]) begin
            recv_flag <= 0;
        end else if (recv_en && !recv_flag && !recv_clr) begin
            recv_reg <= recv_in;
            recv_flag <= 1;
            recv_clr <= 1;
        end
    end

    wire ram_write_n = mem_write_n;

    always @(posedge clk) begin
        trans_en <= 1;
        recv_flag_s <= {recv_flag_s[0], recv_flag};

        recv_reading <= recv_read;
        if (recv_read && !recv_reading) begin
            recv_taken <= ~recv_taken;
        end

        if (!ram_write_n) begin
            if (address == SER_TX) begin
                trans_out <= value_in;
                trans_en <= 0;
            end
        end
    end

    wire reg_out = !mem_read_n && (address & REG_MASK) == SER_TX;

    always @(*) begin
        value_out = 8'h00;
        if (reg_out) begin
            case (address)
                SER_BUSY:  value_out = (tx_busy == 0 ? 8'h00 : 8'b10000000);
                SER_RX:    value_out = recv_reg;
                SER_READY: value_out = (recv_flag_s[1] == 0 ? 8'h00 : 8'b10000000);  // bit 7 set = character waiting
                default: value_out = 8'b0;
            endcase
        end
    end


endmodule
