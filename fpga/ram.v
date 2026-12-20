module ram (
    input clk,
    input mem_read_n,
    input mem_write_n,
    input [15:0] address,
    input [7:0] value_in,
    output reg [7:0] value_out
);
    reg [7:0] memory [0:16383];

    reg [7:0] data;
    wire sel = address[15:14] == 2'b00;

    always @(negedge clk) begin              // or posedge, depending on your bus timing
        if (!mem_write_n && sel)
            memory[address[13:0]] <= value_in;
        data <= memory[address[13:0]];       // unconditional sync read
    end

    assign value_out = (!mem_read_n && sel) ? data : 8'h00;  // mux/OR outside the memory

endmodule
