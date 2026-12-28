// Dual-clock asynchronous FIFO using Gray-code pointers (Cummings style).
// Separate write/read resets (wr_rst, rd_rst) for safe CDC reset release.
// Depth = 2^ADDR_BITS (default: 8 entries x 8 bits).
module async_fifo #(
    parameter DATA_WIDTH = 8,
    parameter ADDR_BITS  = 3
) (
    // Write clock domain
    input  wire                  wr_clk,
    input  wire                  wr_rst,     // active-HIGH, synced to wr_clk
    input  wire                  wr_en,
    input  wire [DATA_WIDTH-1:0] wr_data,
    output reg                   full,
    output wire [ADDR_BITS:0]    wr_level,   // approx items stored (0..DEPTH)

    // Read clock domain
    input  wire                  rd_clk,
    input  wire                  rd_rst,     // active-HIGH, synced to rd_clk
    input  wire                  rd_en,
    output wire [DATA_WIDTH-1:0] rd_data,
    output reg                   empty
);

    localparam DEPTH = 1 << ADDR_BITS;

    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // Binary & Gray pointers (extra MSB helps tell FULL from EMPTY)
    reg [ADDR_BITS:0] wr_bin,  wr_gray;
    reg [ADDR_BITS:0] rd_bin,  rd_gray;

    // 2-FF synchronizers to cross clock domains safely
    reg [ADDR_BITS:0] rd_gray_s1, rd_gray_s2; // rd_gray synced into wr_clk
    reg [ADDR_BITS:0] wr_gray_s1, wr_gray_s2; // wr_gray synced into rd_clk

    function [ADDR_BITS:0] bin_to_gray;
        input [ADDR_BITS:0] b;
        begin
            bin_to_gray = (b >> 1) ^ b;
        end
    endfunction

    function [ADDR_BITS:0] gray_to_bin;
        input [ADDR_BITS:0] g;
        integer i;
        begin
            gray_to_bin[ADDR_BITS] = g[ADDR_BITS];
            for (i = ADDR_BITS - 1; i >= 0; i = i - 1)
                gray_to_bin[i] = gray_to_bin[i + 1] ^ g[i];
        end
    endfunction

    // --------------------
    // Write clock domain
    // --------------------
    wire do_write = wr_en && !full;
    wire [ADDR_BITS:0] wr_bin_next  = wr_bin + {{ADDR_BITS{1'b0}}, do_write};
    wire [ADDR_BITS:0] wr_gray_next = bin_to_gray(wr_bin_next);

    wire full_next = (wr_gray_next == {~rd_gray_s2[ADDR_BITS:ADDR_BITS-1],
                                        rd_gray_s2[ADDR_BITS-2:0]});

    always @(posedge wr_clk or posedge wr_rst) begin
        if (wr_rst) begin
            wr_bin     <= 0;
            wr_gray    <= 0;
            full       <= 1'b0;
            rd_gray_s1 <= 0;
            rd_gray_s2 <= 0;
        end else begin
            rd_gray_s1 <= rd_gray;
            rd_gray_s2 <= rd_gray_s1;

            if (do_write)
                mem[wr_bin[ADDR_BITS-1:0]] <= wr_data;

            wr_bin  <= wr_bin_next;
            wr_gray <= wr_gray_next;
            full    <= full_next;
        end
    end

    wire [ADDR_BITS:0] rd_bin_sync = gray_to_bin(rd_gray_s2);
    assign wr_level = wr_bin - rd_bin_sync;

    // --------------------
    // Read clock domain
    // --------------------
    wire do_read = rd_en && !empty;
    wire [ADDR_BITS:0] rd_bin_next  = rd_bin + {{ADDR_BITS{1'b0}}, do_read};
    wire [ADDR_BITS:0] rd_gray_next = bin_to_gray(rd_bin_next);

    wire empty_next = (rd_gray_next == wr_gray_s2);

    assign rd_data = mem[rd_bin[ADDR_BITS-1:0]];

    always @(posedge rd_clk or posedge rd_rst) begin
        if (rd_rst) begin
            rd_bin     <= 0;
            rd_gray    <= 0;
            empty      <= 1'b1;
            wr_gray_s1 <= 0;
            wr_gray_s2 <= 0;
        end else begin
            wr_gray_s1 <= wr_gray;
            wr_gray_s2 <= wr_gray_s1;

            rd_bin  <= rd_bin_next;
            rd_gray <= rd_gray_next;
            empty   <= empty_next;
        end
    end

endmodule
