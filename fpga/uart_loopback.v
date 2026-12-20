module uart_loopback(
    input clk,          // 27 MHz clock input
    output uart_tx,
    input uart_rx
);

    reg [7:0] tx_data = 8'd0;
    reg tx_en = 1'b1;          // Active-LOW: 1 = idle, 0 = start transmit
    wire rx_en = 1'b0;         // Active-LOW: 0 = receiver always enabled

    wire tx_busy;
    wire ready;
    wire [7:0] rx_data;        // Wire driven by uart_Rx
    reg ready_clr = 1'b0;

    uart test_uart(
        .data_in(tx_data),
        .Tx_en(tx_en),
        .clk_50m(clk),
        .Tx(uart_tx),
        .Tx_busy(tx_busy),
        .Rx(uart_rx),
        .Rx_en(rx_en),
        .ready(ready),
        .ready_clr(ready_clr),
        .data_out(rx_data)
    );

    always @(posedge clk) begin
        ready_clr <= 1'b0;
        tx_en <= 1'b1;         // Default to idle (active-low)

        // Only trigger once when new byte arrives and transmitter is free
        if (ready && !ready_clr && !tx_busy) begin
            tx_data <= rx_data; // Copy received byte to TX input
            tx_en <= 1'b0;      // Pulse active-low start for 1 clock
            ready_clr <= 1'b1;  // Clear receiver ready flag
        end
    end

endmodule
