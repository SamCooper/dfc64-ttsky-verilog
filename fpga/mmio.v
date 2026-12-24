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

    reg [7:0] recv_reg;
    reg recv_flag = 1'b0;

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
        .Rx(uart_rx),
        .Rx_en(rx_en),
        .ready(recv_en),
        .ready_clr(recv_clr),
        .data_out(recv_in)
    );

    wire ram_write_n = mem_write_n;

    always @(posedge clk) begin
        trans_en <= 1;
        recv_clr <= 0;

        if (!mem_read_n && address == 16'h7F02) begin
            recv_flag <= 0;
        end

        if (recv_en == 1) begin
            recv_reg <= recv_in;
            recv_flag <=1;
            recv_clr <= 1;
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
            16'h7F03: value_out = (recv_flag == 0 ? 8'h01 : 8'h00);
            default: value_out = 8'b0;
        endcase
        end
    end


endmodule
