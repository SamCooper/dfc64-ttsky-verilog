// Testbench Module: uart_TB
// Description: This testbench is designed to verify the functionality of a UART module 
// by implementing a serial loopback. It transmits data bytes and checks if the received 
// data matches the transmitted data. This ensures both the transmitter and receiver 
// components of the UART are functioning correctly.

//`include "uart.v" // Include the UART module definition

module uart_loopback(
    input clk,          // clk input
    output uart_tx,
    input uart_rx
);

    // Testbench control signals
    reg [7:0] data = 0;      // Data to be transmitted
    reg enable = 0;          // Enable signal for transmitter
    reg Rx_en = 0;           // Enable signal for receiver

    // UART module outputs to be monitored
    wire Tx_busy;            // Indicates if the transmitter is busy
    wire ready;              // Indicates if the receiver has data ready
    reg [7:0] Rx_data;      // Holds the data received from the UART

    reg ready_clr = 0;       // Signal to clear the 'ready' flag in the receiver

    // Instantiation of the UART module
    uart test_uart(
        .data_in(data),
        .Tx_en(enable),
        .clk_50m(clk),
        .Tx(uart_tx),
        .Tx_busy(Tx_busy),
        .Rx(uart_rx),
        .Rx_en(Rx_en),       // Connect the Rx_en signal
        .ready(ready),
        .ready_clr(ready_clr),
        .data_out(Rx_data)
    );

    // Initial block to setup and start the test
    // initial begin
    //     $dumpfile("uart.vcd");  // Set up the VCD file for waveform analysis
    //     $dumpvars(0, uart_TB);  // Record simulation data for all variables in the testbench
        
    //     // Initial state of control signals
    //     enable <= 1'b1;  // Initially enable the transmitter
    //     Rx_en <= 1'b1;   // Initially enable the receiver
    //     #2 enable <= 1'b0;  // Disable after a short delay to simulate a transmission trigger
    //     #2 Rx_en <= 1'b0;   // Disable after a short delay
    // end

    // Check the received data when it is ready
    always @(posedge clk) begin
        ready_clr <= 0;  // Reset the ready clear signal
        enable <= 1'b0;    // Toggle enable signals to mimic behavior
        Rx_en <= 1'b0;

        if (ready == 1) begin 
            ready_clr <= 1;  // Clear the ready signal after a delay to process the received data
            
            // Prepare for the next test iteration
            Rx_data <= data;  // Increment the data to send
            enable <= 1'b1;       // Re-enable the transmitter
            Rx_en <= 1'b1;        // Re-enable the receiver
        end
    end
endmodule
