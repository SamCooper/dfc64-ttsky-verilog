module reg_timer (
    input clk,
    input rst_n,
    input mem_read_n,
    input mem_write_n,
    input [15:0] address,
    input [7:0] value_in,
    output reg [7:0] value_out
);

    localparam REG_MASK   = 16'hFFF0;
    localparam PERF_CTRL  = 16'h9070;
    localparam PERF_COUNT = 16'h9074;

    reg [31:0] counter = 32'h00000000;
    reg [7:0]  mode = 8'h00;

    always @(posedge clk) begin
        if (!rst_n) begin
            counter <= 32'h00000000;
            mode <= 8'h00;
        end else begin
            if (mode[0] == 1) begin
                counter <= counter + 1;
                if (&counter) begin
                    mode[7] <= 1'b1;
                end
            end

            if (!mem_write_n && address == PERF_CTRL) begin
                mode[1:0] <= value_in[1:0];

                if (value_in[2] == 1'b1) begin
                    counter <= 32'h00000000;
                    mode[7] <= 0;
                end
            end
        end
    end

    wire reg_out = !mem_read_n && (address & REG_MASK) == PERF_CTRL;

    always @(*) begin
        value_out = 8'h00;
        if (reg_out) begin
            case (address)
                PERF_CTRL:        value_out = mode;
                (PERF_COUNT + 0): value_out = counter[7:0];
                (PERF_COUNT + 1): value_out = counter[15:8];
                (PERF_COUNT + 2): value_out = counter[23:16];
                (PERF_COUNT + 3): value_out = counter[31:24];
                default: value_out = 8'b0;
            endcase
        end
    end

endmodule
