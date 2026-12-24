// One address byte: a pair of 74HC163s, as described in README.md.
// Clear and load are synchronous, and tc is combinational so that the upper
// byte increments on the same clock edge as the lower byte wraps.
module latch (
    input clk,
    input rst_n,
    input load_n,
    input inc,
    input [7:0] value_in,
    output reg [7:0] address,
    output wire tc
);
    assign tc = inc && (address == 8'hFF);

    always @(posedge clk) begin
        if (!rst_n) begin
            address <= 8'h00;
        end else if (!load_n) begin
            address <= value_in;
        end else if (inc) begin
            address <= address + 8'd1;
        end
    end

endmodule
