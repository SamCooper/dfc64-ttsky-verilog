module mmio (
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

    reg [7:0] trans_out;
    reg       trans_en;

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
    wire recv_read = !mem_read_n && address == 16'h7F02;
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

        // Tell the receive logic once per read of $7F02, at the end of the read
        recv_reading <= recv_read;
        if (recv_read && !recv_reading) begin
            recv_taken <= ~recv_taken;
        end

        if (!ram_write_n) begin
            if (address == 16'h7F00) begin
                trans_out <= value_in;
                trans_en <= 0;
            end
        // end else if (!mem_read_n) begin
        //     if (address == 16'h8001) begin
        //         value_out <= tx_busy == 0 ? 8'h00 : 8'h01;
        //     end
        //     if (address == 16'h8002) begin
        //         value_out <= recv_reg;
        //         recv_flag <= 0;
        //     end
        //     if (address == 16'h8003) begin
        //         value_out <= recv_flag == 0 ? 8'h01 : 8'h00;
        //     end
        end
    end

    wire mimo_out = !mem_read_n && address[15:14] == 2'b01;

    always @(*) begin
        value_out = 8'h00;
        if (mimo_out) begin
        case (address)
            16'h7F01: value_out = (tx_busy == 0 ? 8'h00 : 8'h01);
            16'h7F02: value_out = recv_reg;
            16'h7F03: value_out = (recv_flag_s[1] == 0 ? 8'h01 : 8'h00);  // 0 = character available
            default: value_out = 8'b0;
        endcase
        end
    end


endmodule
