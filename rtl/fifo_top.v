// DE10-Lite live demo for the dual-clock Async FIFO.
// Two clean clock domains:
//   wr_clk = 50 MHz (MAX10_CLK1_50)
//   rd_clk = 12.5 MHz (free-running MAX10_CLK1_50 / 4, no reset glitches!)
//
// Modes:
//   SW[0] = 0 -> Fast self-test (BIST): writes & reads continuously at full speed,
//                checks every byte, lights LEDR[0] = PASS (0 errors).
//   SW[0] = 1 -> Slow visual mode:
//                SW[1] = 1 pushes a new byte every 0.5 s
//                SW[2] = 1 pops a byte every 1.0 s
//   KEY[0]    -> Reset (active-LOW)
module fifo_top (
    input  wire       MAX10_CLK1_50,
    input  wire [1:0] KEY,
    input  wire [9:0] SW,
    output wire [9:0] LEDR,
    output wire [7:0] HEX0,
    output wire [7:0] HEX1,
    output wire [7:0] HEX2,
    output wire [7:0] HEX3,
    output wire [7:0] HEX4,
    output wire [7:0] HEX5
);

    wire raw_rst = ~KEY[0];

    // Write clock = 50 MHz
    wire wr_clk = MAX10_CLK1_50;

    // Read clock = 12.5 MHz (free-running, never reset -> glitch-free!)
    reg [1:0] rd_div = 2'd0;
    always @(posedge MAX10_CLK1_50)
        rd_div <= rd_div + 2'd1;
    wire rd_clk = rd_div[1];

    // 2-FF reset synchronizers (async assert, sync deassert)
    reg [1:0] wr_rst_pipe = 2'b11;
    always @(posedge wr_clk or posedge raw_rst) begin
        if (raw_rst) wr_rst_pipe <= 2'b11;
        else         wr_rst_pipe <= {wr_rst_pipe[0], 1'b0};
    end
    wire wr_rst = wr_rst_pipe[1];

    reg [1:0] rd_rst_pipe = 2'b11;
    always @(posedge rd_clk or posedge raw_rst) begin
        if (raw_rst) rd_rst_pipe <= 2'b11;
        else         rd_rst_pipe <= {rd_rst_pipe[0], 1'b0};
    end
    wire rd_rst = rd_rst_pipe[1];

    // Synchronize slide switches into each clock domain (2-FF)
    reg [1:0] sw0_wr = 0, sw1_wr = 0;
    always @(posedge wr_clk or posedge wr_rst) begin
        if (wr_rst) begin
            sw0_wr <= 0;
            sw1_wr <= 0;
        end else begin
            sw0_wr <= {sw0_wr[0], SW[0]};
            sw1_wr <= {sw1_wr[0], SW[1]};
        end
    end

    reg [1:0] sw0_rd = 0, sw2_rd = 0;
    always @(posedge rd_clk or posedge rd_rst) begin
        if (rd_rst) begin
            sw0_rd <= 0;
            sw2_rd <= 0;
        end else begin
            sw0_rd <= {sw0_rd[0], SW[0]};
            sw2_rd <= {sw2_rd[0], SW[2]};
        end
    end

    // Wait a few cycles after reset release before starting writes
    // so both clock domains are cleanly out of reset.
    reg [4:0] start_cnt = 0;
    reg       go_wr     = 0;
    always @(posedge wr_clk or posedge wr_rst) begin
        if (wr_rst) begin
            start_cnt <= 0;
            go_wr     <= 0;
        end else if (start_cnt == 5'd31) begin
            go_wr     <= 1'b1;
        end else begin
            start_cnt <= start_cnt + 5'd1;
        end
    end

    // Slow enable pulses for visual demo mode
    reg [24:0] wr_slow_cnt = 0;
    reg        wr_slow_tick = 0;
    always @(posedge wr_clk or posedge wr_rst) begin
        if (wr_rst) begin
            wr_slow_cnt  <= 0;
            wr_slow_tick <= 0;
        end else if (wr_slow_cnt == 25'd24_999_999) begin // 0.5 s
            wr_slow_cnt  <= 0;
            wr_slow_tick <= 1'b1;
        end else begin
            wr_slow_cnt  <= wr_slow_cnt + 25'd1;
            wr_slow_tick <= 1'b0;
        end
    end

    reg [23:0] rd_slow_cnt = 0;
    reg        rd_slow_tick = 0;
    always @(posedge rd_clk or posedge rd_rst) begin
        if (rd_rst) begin
            rd_slow_cnt  <= 0;
            rd_slow_tick <= 0;
        end else if (rd_slow_cnt == 24'd12_499_999) begin // 1.0 s @ 12.5 MHz
            rd_slow_cnt  <= 0;
            rd_slow_tick <= 1'b1;
        end else begin
            rd_slow_cnt  <= rd_slow_cnt + 24'd1;
            rd_slow_tick <= 1'b0;
        end
    end

    // 1 Hz heartbeat LED (LEDR[9])
    reg [24:0] hb_cnt = 0;
    reg        hb_led = 0;
    always @(posedge wr_clk) begin
        if (hb_cnt == 25'd24_999_999) begin
            hb_cnt <= 0;
            hb_led <= ~hb_led;
        end else begin
            hb_cnt <= hb_cnt + 25'd1;
        end
    end

    // FIFO instance
    wire       full, empty;
    wire [3:0] wr_level;
    wire [7:0] rd_data;

    reg  [7:0] wr_data = 0;
    wire       wr_en   = go_wr && (sw0_wr[1] ? (sw1_wr[1] && wr_slow_tick) : 1'b1);

    always @(posedge wr_clk or posedge wr_rst) begin
        if (wr_rst)
            wr_data <= 8'd0;
        else if (wr_en && !full)
            wr_data <= wr_data + 8'd1;
    end

    wire       rd_en   = sw0_rd[1] ? (sw2_rd[1] && rd_slow_tick) : 1'b1;
    reg  [7:0] expected = 0;
    reg  [7:0] last_rd  = 0;
    reg  [7:0] err_cnt  = 0;

    always @(posedge rd_clk or posedge rd_rst) begin
        if (rd_rst) begin
            expected <= 8'd0;
            last_rd  <= 8'd0;
            err_cnt  <= 8'd0;
        end else if (rd_en && !empty) begin
            last_rd <= rd_data;
            if (rd_data != expected && err_cnt != 8'hFF)
                err_cnt <= err_cnt + 8'd1;
            expected <= expected + 8'd1;
        end
    end

    async_fifo #(
        .DATA_WIDTH(8),
        .ADDR_BITS(3)
    ) u_fifo (
        .wr_clk   (wr_clk),
        .wr_rst   (wr_rst),
        .wr_en    (wr_en),
        .wr_data  (wr_data),
        .full     (full),
        .wr_level (wr_level),
        .rd_clk   (rd_clk),
        .rd_rst   (rd_rst),
        .rd_en    (rd_en),
        .rd_data  (rd_data),
        .empty    (empty)
    );

    wire pass_ok = (err_cnt == 8'd0);

    // LEDs:
    //   LEDR[9]   = 1 Hz heartbeat
    //   LEDR[8:5] = FIFO fill level (0..8)
    //   LEDR[3]   = FULL
    //   LEDR[2]   = EMPTY
    //   LEDR[1]   = ERROR
    //   LEDR[0]   = PASS (0 errors)
    assign LEDR = {hb_led, wr_level, 1'b0, full, empty, ~pass_ok, pass_ok};

    function [7:0] hex_to_seg;
        input [3:0] n;
        begin
            case (n)
                4'h0: hex_to_seg = 8'b1100_0000;
                4'h1: hex_to_seg = 8'b1111_1001;
                4'h2: hex_to_seg = 8'b1010_0100;
                4'h3: hex_to_seg = 8'b1011_0000;
                4'h4: hex_to_seg = 8'b1001_1001;
                4'h5: hex_to_seg = 8'b1001_0010;
                4'h6: hex_to_seg = 8'b1000_0010;
                4'h7: hex_to_seg = 8'b1111_1000;
                4'h8: hex_to_seg = 8'b1000_0000;
                4'h9: hex_to_seg = 8'b1001_0000;
                4'hA: hex_to_seg = 8'b1000_1000;
                4'hB: hex_to_seg = 8'b1000_0011;
                4'hC: hex_to_seg = 8'b1100_0110;
                4'hD: hex_to_seg = 8'b1010_0001;
                4'hE: hex_to_seg = 8'b1000_0110;
                4'hF: hex_to_seg = 8'b1000_1110;
                default: hex_to_seg = 8'b1111_1111;
            endcase
        end
    endfunction

    assign HEX5 = hex_to_seg(err_cnt[7:4]);
    assign HEX4 = hex_to_seg(err_cnt[3:0]);
    assign HEX3 = hex_to_seg(last_rd[7:4]);
    assign HEX2 = hex_to_seg(last_rd[3:0]);
    assign HEX1 = 8'b1111_1111;
    assign HEX0 = hex_to_seg(wr_level);

endmodule
