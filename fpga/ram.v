module ram (
    input clk,
    input mem_read_n,
    input mem_write_n,
    input [14:0] address,
    input [7:0] value_in,
    output reg [7:0] value_out
);
    reg [7:0] memory [32365];

    always @(posedge clk) begin
        if (!mem_read_n) begin
            value_out <= memory[address];
        end
        else if (!mem_write_n) begin
            memory[address] <= value_in;
        end
    end

endmodule
