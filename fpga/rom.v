module rom (
    input clk,
    input mem_read_n,
    input [15:0] address,
    output reg [7:0] value_out
);
    reg [7:0] memory [0:32767];

    localparam RESET_VECTOR = 16'hFFFC;
    localparam program_start = 16'hC000;

    initial begin
        //$readmemh("rom.hex", memory, 15'h7F00);

        memory[RESET_VECTOR[14:0]] = program_start[7:0];
        memory[RESET_VECTOR[14:0] + 1] = program_start[15:8];

        memory[program_start[14:0] + 0] = 8'hA9;  // LDA #imm
        memory[program_start[14:0] + 1] = 8'h61;
        memory[program_start[14:0] + 2] = 8'h8D;  // STA abs
        memory[program_start[14:0] + 3] = 8'h00;
        memory[program_start[14:0] + 4] = 8'h7F;
        memory[program_start[14:0] + 5] = 8'hAD;  // LDA abs
        memory[program_start[14:0] + 6] = 8'h01;
        memory[program_start[14:0] + 7] = 8'h7F;
        memory[program_start[14:0] + 8] = 8'hD0;  // BNE abs
        memory[program_start[14:0] + 9] = 8'hFB;
        memory[program_start[14:0] + 10] = 8'h4C;  // JMP abs
        memory[program_start[14:0] + 11] = program_start[7:0];
        memory[program_start[14:0] + 12] = program_start[15:8];
    end

    reg [7:0] data;
    always @(negedge clk) begin
        data <= memory[address[14:0]];
    end

    assign value_out = (!mem_read_n && address[15]) ? data : 8'h00;  // or mux in the harness

endmodule
