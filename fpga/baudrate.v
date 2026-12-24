// Module: baudrate
// Description: This module divides a 50 MHz input clock to generate enable signals
// for both transmitting (Tx) and receiving (Rx) that operate at a baud rate of 115200.
// The Rx clock is additionally oversampled by 16x to increase the reliability of data reception.

module baudrate(
    input wire clk_50m,       // Input clock at 50 MHz
    output wire Rxclk_en,     // Enable signal for the Rx clock, oversampled
    output wire Txclk_en      // Enable signal for the Tx clock
);

    // Parameters for calculating the number of clock cycles per baud bit
    // Rx needs 27000000 / (115200 * 16) = 14.65 clocks per tick. Rounding that to a
    // whole number is up to 4.6% out, so mix 14s and 15s to get the exact average.
    localparam RX_CLOCK = 25'd27000000;
    localparam RX_STEP  = 25'd1843200;               // 115200 * 16
    parameter TX_ACC_MAX = 27000000 / 115200;        // Calculate max count for Tx
    parameter TX_ACC_WIDTH = $clog2(TX_ACC_MAX);     // Determine bit width needed for Tx accumulator

    // Accumulators for baud rate generation
    reg [24:0] rx_acc = 25'd0;            // Rx accumulator, initialized to 0
    reg [TX_ACC_WIDTH - 1:0] tx_acc = 0;  // Tx accumulator, initialized to 0

    // Generate Rx and Tx clock enable signals
    // Enable signals are active when accumulators reset
    assign Rxclk_en = (rx_acc >= RX_CLOCK - RX_STEP);
    assign Txclk_en = (tx_acc == 0);

    // Baud rate clock generation for Rx
    // This clock is oversampled by 16x for better sampling of incoming data
    always @(posedge clk_50m) begin
        if (Rxclk_en) begin
            rx_acc <= rx_acc + RX_STEP - RX_CLOCK;  // Tick, and keep the remainder
        end else begin
            rx_acc <= rx_acc + RX_STEP;
        end
    end

    // Baud rate clock generation for Tx
    // This clock matches the baud rate of 115200 for data transmission
    always @(posedge clk_50m) begin
        if (tx_acc == TX_ACC_MAX - 1)  // Check if the accumulator has reached its max value
            tx_acc <= 0;               // Reset the accumulator
        else
            tx_acc <= tx_acc + 1;      // Increment the accumulator
    end

endmodule
