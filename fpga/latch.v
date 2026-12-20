module latch (
    input clk,
    input rst_n,
    input load_n,
    input inc,
    input [7:0] value_in,
    output reg [7:0] address,
    output reg tc
);
    always @(posedge clk or negedge rst_n) begin
        tc <= 0;
        if (!rst_n) begin
            address <= 0;
            tc <= 0;
        end
        else if (!load_n) begin
            address <= value_in;
        end
        else if (inc) begin
            {tc, address} <= address + 1;
        end
    end

endmodule
