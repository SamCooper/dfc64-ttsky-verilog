module ram (
    input clk,
    input mem_read_n,
    input mem_write_n,
    input [15:0] address,
    input [7:0] value_in,
    output reg [7:0] value_out
);
    reg [7:0] memory [0:32767];

    reg [7:0] data;
    wire sel = !address[15];     // $0000-$7FFF

    always @(negedge clk) begin
        if (!mem_write_n && sel)
            memory[address[14:0]] <= value_in;
        data <= memory[address[14:0]];
    end

    assign value_out = (!mem_read_n && sel) ? data : 8'h00;

endmodule
