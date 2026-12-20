module rom (
    input clk,
    input mem_read_n,
    input [15:0] address,
    output reg [7:0] value_out
);
    reg [7:0] memory [32365];

    always @(posedge clk) begin
        if (!mem_read_n && address[15] == 1) begin
            value_out <= memory[address[14:0]];
        end
    end

endmodule
