// Reads the Tang Nano's SPI flash chip, 256 bytes at a time. See disk-and-menu.md.
//
// The registers run on the CPU clock (clk) and the flash signals on the board clock (sys_clk). To start
// a read, the CPU side flips `request`. The flash side flips `done` to match when the buffer is full. A level
// change crosses safely between the clocks, however different their speeds are.
module reg_flash (
    input sys_clk,
    input clk,
    input rst_n,
    input mem_read_n,
    input mem_write_n,
    input [15:0] address,
    input [7:0] value_in,
    output reg [7:0] value_out,
    output reg flash_clk,
    output reg flash_cs_n,
    output flash_mosi,
    input flash_miso
);

    localparam REG_MASK      = 16'hFFF0;
    localparam BUF_MASK      = 16'hFF00;
    localparam FLASH_ADDR    = 16'h9860; // RW  Address in the 4 MB flash, 3 bytes, low byte first
    localparam FLASH_CMD     = 16'h9863; // W   Starts a command
    localparam FLASH_STATUS  = 16'h9864; // R   Bit 7 busy, bit 6 last command failed
    localparam FLASH_BUF     = 16'h9B00; // R   256 byte buffer

    localparam CMD_READ      = 8'h01;    // The only command so far. All others fail
    localparam SPI_READ      = 8'h03;    // The flash chip's own read command

    // ---- Registers, on the CPU clock ----

    reg [23:0] flash_addr = 24'h000000;
    reg        busy = 1'b0;
    reg        failed = 1'b0;
    reg        request = 1'b0;
    reg        done = 1'b0;              // sys_clk
    reg [1:0]  done_s = 2'b00;           // done, synchronised to the CPU clock

    always @(posedge clk) begin
        if (!rst_n) begin
            flash_addr <= 24'h000000;
            busy <= 1'b0;
            failed <= 1'b0;
            request <= 1'b0;
            done_s <= 2'b00;
        end else begin
            done_s <= {done_s[0], done};

            // Finished: move the address on past the block, ready for the next read
            if (busy && done_s[1] == request) begin
                busy <= 1'b0;
                flash_addr[23:8] <= flash_addr[23:8] + 1'b1;
            end

            if (!mem_write_n) begin
                case (address)
                    (FLASH_ADDR + 0): flash_addr[7:0]   <= value_in;
                    (FLASH_ADDR + 1): flash_addr[15:8]  <= value_in;
                    (FLASH_ADDR + 2): flash_addr[23:16] <= value_in;
                    FLASH_CMD: begin
                        // A command given while busy is ignored
                        if (!busy) begin
                            if (value_in == CMD_READ) begin
                                request <= ~request;
                                busy <= 1'b1;
                                failed <= 1'b0;
                            end else begin
                                failed <= 1'b1;
                            end
                        end
                    end
                    default: begin
                    end
                endcase
            end
        end
    end

    // ---- Flash signals, on the board clock ----

    localparam STATE_IDLE  = 2'b00;      // Waiting for a request
    localparam STATE_SHIFT = 2'b01;      // Sending the command and address, then reading the data
    localparam STATE_GAP   = 2'b10;      // Keeping the chip deselected for a while

    // Counts the bits. It starts 32 below zero, for the command and address, so that it is 0 at the first
    // bit of the data. The byte's place in the buffer is then bits 10-3.
    localparam FIRST_BIT = 12'hFE0;
    localparam LAST_BIT  = 12'h7FF;

    reg [1:0]  state = STATE_IDLE;
    reg [1:0]  rst_s = 2'b00;            // rst_n, synchronised to sys_clk
    reg [1:0]  request_s = 2'b00;        // request, synchronised to sys_clk
    reg [11:0] bit_count = FIRST_BIT;
    reg [31:0] shift_out = 32'h00000000;
    reg [6:0]  shift_in = 7'h00;         // the first 7 bits of the byte being received
    reg [2:0]  gap = 3'd0;

    initial begin
        flash_clk = 1'b0;
        flash_cs_n = 1'b1;
    end

    assign flash_mosi = shift_out[31];

    always @(posedge sys_clk) begin
        rst_s <= {rst_s[0], rst_n};
        request_s <= {request_s[0], request};

        if (!rst_s[1]) begin
            state <= STATE_GAP;
            request_s <= 2'b00;
            done <= 1'b0;
            gap <= 3'd0;
            flash_clk <= 1'b0;
            flash_cs_n <= 1'b1;
        end else begin
            case (state)
                STATE_IDLE: begin
                    if (request_s[1] != done) begin
                        // flash_addr is steady: it was written before the command
                        shift_out <= {SPI_READ, flash_addr[23:8], 8'h00};
                        bit_count <= FIRST_BIT;
                        flash_cs_n <= 1'b0;
                        state <= STATE_SHIFT;
                    end
                end
                STATE_SHIFT: begin
                    flash_clk <= ~flash_clk;
                    if (!flash_clk) begin
                        // Rising edge: both sides sample
                        shift_in <= {shift_in[5:0], flash_miso};
                    end else begin
                        // Falling edge: put out the next bit
                        shift_out <= {shift_out[30:0], 1'b0};
                        bit_count <= bit_count + 1'b1;
                        if (bit_count == LAST_BIT) begin
                            done <= request_s[1];
                            gap <= 3'd0;
                            state <= STATE_GAP;
                        end
                    end
                end
                STATE_GAP: begin
                    // 8 clocks, about 300 ns at 27 MHz
                    flash_cs_n <= 1'b1;
                    gap <= gap + 1'b1;
                    if (gap == 3'd7) begin
                        state <= STATE_IDLE;
                    end
                end
                default: begin
                    state <= STATE_GAP;
                end
            endcase
        end
    end

    // ---- Buffer ----

    // Yosys only makes this from distributed RAM if the write is alone in its block, with no reset
    reg [7:0] buffer [0:255];

    wire buffer_write = state == STATE_SHIFT && !flash_clk && !bit_count[11] && bit_count[2:0] == 3'd7;

    always @(posedge sys_clk) begin
        if (buffer_write) begin
            buffer[bit_count[10:3]] <= {shift_in, flash_miso};
        end
    end

    // ---- Reading, by the CPU ----

    wire reg_out = !mem_read_n && (address & REG_MASK) == FLASH_ADDR;
    wire buf_out = !mem_read_n && (address & BUF_MASK) == FLASH_BUF;

    always @(*) begin
        value_out = 8'h00;
        if (buf_out) begin
            value_out = buffer[address[7:0]];
        end else if (reg_out) begin
            case (address)
                (FLASH_ADDR + 0): value_out = flash_addr[7:0];
                (FLASH_ADDR + 1): value_out = flash_addr[15:8];
                (FLASH_ADDR + 2): value_out = flash_addr[23:16];
                FLASH_STATUS:     value_out = {busy, failed, 6'b000000};
                default: value_out = 8'h00;
            endcase
        end
    end

endmodule
