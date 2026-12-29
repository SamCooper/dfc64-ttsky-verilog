module rom (
    input clk,
    input mem_read_n,
    input [15:0] address,
    output reg [7:0] value_out
);
    reg [7:0] memory [0:16383];

    // Made from an assembly program by make_rom.sh. The path is relative to the
    // fpga folder, so run synthesis and simulation from there.
    initial begin
        $readmemh("build/out/rom.hex", memory);
    end

    reg [7:0] data;
    always @(negedge clk) begin
        data <= memory[address[13:0]];
    end

    assign value_out = (!mem_read_n && (address[15:14] == 2'b11)) ? data : 8'h00;  // or mux in the harness

endmodule
