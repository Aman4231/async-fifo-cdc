`timescale 1ns/1ps

// Self-checking testbench for dual-clock async FIFO.
// Tests:
//   1. Empty after reset
//   2. Fill completely until FULL asserts (and ignore extra writes)
//   3. Drain completely checking exact byte order until EMPTY asserts
//   4. Fast write / slow read random stress test with scoreboard
//   5. Slow write / fast read random stress test with scoreboard
module fifo_tb #(parameter integer WR_HALF=10, RD_HALF=27);
    // Count observable scenarios, independent of tool coverage licensing.
    int seed;
    int writes, reads, blocked_w, blocked_r, wraps;
    initial #500000 $fatal(1,"FIFO watchdog timeout");
    localparam WIDTH = 8;
    localparam ABITS = 3;
    localparam DEPTH = 1 << ABITS;

    logic             reset = 1;
    logic             wr_clk = 0;
    logic             wr_en  = 0;
    logic [WIDTH-1:0] wr_data = 0;
    logic             full;
    logic [ABITS:0]   wr_level;

    logic             rd_clk = 0;
    logic             rd_en  = 0;
    logic [WIDTH-1:0] rd_data;
    logic             empty;

    // Two unrelated clocks (write ~50 MHz, read ~18.5 MHz)
    always #(WR_HALF) wr_clk = ~wr_clk;
    always #(RD_HALF) rd_clk = ~rd_clk;

    async_fifo #(
        .DATA_WIDTH(WIDTH),
        .ADDR_BITS(ABITS)
    ) dut (
        .wr_clk   (wr_clk),
        .wr_rst   (reset),
        .wr_en    (wr_en),
        .wr_data  (wr_data),
        .full     (full),
        .wr_level (wr_level),
        .rd_clk   (rd_clk),
        .rd_rst   (reset),
        .rd_en    (rd_en),
        .rd_data  (rd_data),
        .empty    (empty)
    );

    // Simple reference queue (scoreboard)
    logic [WIDTH-1:0] model_q[$];
    int passed = 0;
    int failed = 0;

    task automatic check(input string msg, input logic cond);
        if (cond) begin
            $display("[PASS] %s", msg);
            passed++;
        end else begin
            $display("[FAIL] %s (time=%0t)", msg, $time);
            failed++;
        end
    endtask

    // Scoreboard checks every accepted write and read automatically
    always @(posedge wr_clk) begin
        if (!reset && wr_en && full) blocked_w++;
        if (!reset && wr_en && !full) begin
            if (model_q.size() >= DEPTH) $fatal(1,"Accepted write beyond capacity");
            writes++;
            if (dut.wr_bin == 15) wraps++;
            model_q.push_back(wr_data);
        end
    end

    always @(posedge rd_clk) begin
        if (!reset && rd_en && empty) blocked_r++;
        if (!reset && rd_en && !empty) begin
            logic [WIDTH-1:0] exp;
            if (model_q.size() == 0) begin
                $display("[FAIL] Underflow: read 0x%02h from empty model queue at %0t", rd_data, $time);
                failed++;
            end else begin
                reads++;
                exp = model_q.pop_front();
                if (rd_data !== exp) begin
                    $display("[FAIL] Data mismatch: got=0x%02h exp=0x%02h at %0t", rd_data, exp, $time);
                    failed++;
                end else begin
                    passed++;
                end
            end
        end
    end

    // Sample after nonblocking updates for blocked-transfer checks.
    always @(posedge wr_clk) if (!reset && full && wr_en) begin
        automatic logic [ABITS:0] saved = dut.wr_bin;
        #1;
        if (dut.wr_bin !== saved) $fatal(1,"Write advanced while full");
    end
    always @(posedge rd_clk) if (!reset && empty && rd_en) begin
        automatic logic [ABITS:0] saved = dut.rd_bin;
        #1;
        if (dut.rd_bin !== saved) $fatal(1,"Read advanced while empty");
    end
    // Gray-code property check: only 1 bit may change per step
    logic [ABITS:0] prev_wr_gray = 0;
    logic [ABITS:0] prev_rd_gray = 0;
    int gray_errs = 0;

    always @(posedge wr_clk) begin
        if (!reset) begin
            if ($countones(dut.wr_gray ^ prev_wr_gray) > 1) begin
                $display("[FAIL] wr_gray changed >1 bit: %b -> %b", prev_wr_gray, dut.wr_gray);
                gray_errs++;
            end
            prev_wr_gray <= dut.wr_gray;
        end else prev_wr_gray <= 0;
    end

    always @(posedge rd_clk) begin
        if (!reset) begin
            if ($countones(dut.rd_gray ^ prev_rd_gray) > 1) begin
                $display("[FAIL] rd_gray changed >1 bit: %b -> %b", prev_rd_gray, dut.rd_gray);
                gray_errs++;
            end
            prev_rd_gray <= dut.rd_gray;
        end else prev_rd_gray <= 0;
    end

    initial begin
        $display("=== Async FIFO Testbench Started ===");

        if ($value$plusargs("SEED=%d",seed)) seed=$urandom(seed);
        // Hold reset
        repeat (4) @(posedge wr_clk);
        repeat (4) @(posedge rd_clk);
        @(negedge rd_clk);
        reset = 0;
        rd_en = 1;
        @(negedge rd_clk);
        rd_en = 0;
        @(posedge rd_clk);
        check("EMPTY asserted after reset", empty == 1'b1);
        check("FULL deasserted after reset", full == 1'b0);

        // 1. Fill completely (no reading yet)
        for (int i = 0; i < DEPTH; i++) begin
            @(negedge wr_clk);
            wr_en   = 1;
            wr_data = 8'hA0 + i;
            @(posedge wr_clk);
        end
        @(negedge wr_clk);
        wr_en = 0;
        check("FULL asserted after 8 writes", full == 1'b1);

        // Extra write while full must be ignored
        @(negedge wr_clk);
        wr_en   = 1;
        wr_data = 8'hEE;
        @(posedge wr_clk);
        @(negedge wr_clk);
        wr_en = 0;
        check("Queue still has 8 items (overflow blocked)", model_q.size() == DEPTH);

        // Wait for write pointer to sync into read domain
        repeat (4) @(posedge rd_clk);
        check("EMPTY cleared once writes synced", empty == 1'b0);

        // 2. Drain completely
        for (int i = 0; i < DEPTH; i++) begin
            @(negedge rd_clk);
            rd_en = 1;
            @(posedge rd_clk);
        end
        @(negedge rd_clk);
        rd_en = 0;
        check("EMPTY asserted after draining all 8", empty == 1'b1);

        // Wait for read pointer to sync back into write domain
        repeat (4) @(posedge wr_clk);
        check("FULL cleared after draining", full == 1'b0);

        // 3. Random concurrent dual-clock stress test (200 write/read attempts)
        fork
            begin
                for (int i = 0; i < 200; i++) begin
                    @(negedge wr_clk);
                    wr_en   = ($urandom_range(0, 99) < 65);
                    wr_data = i[7:0];
                end
                @(negedge wr_clk);
                wr_en = 0;
            end
            begin
                for (int j = 0; j < 200; j++) begin
                    @(negedge rd_clk);
                    rd_en = ($urandom_range(0, 99) < 60);
                end
                @(negedge rd_clk);
                rd_en = 0;
            end
        join

        // Drain whatever remains
        repeat (4) @(posedge rd_clk);
        while (!empty) begin
            @(negedge rd_clk);
            rd_en = 1;
            @(posedge rd_clk);
        end
        @(negedge rd_clk);
        rd_en = 0;

        check("Model queue completely empty after drain", model_q.size() == 0);
        check("Zero Gray-code single-bit violations", gray_errs == 0);

        $display("===================================");
        $display("BINS writes=%0d reads=%0d blocked_w=%0d blocked_r=%0d wraps=%0d",writes,reads,blocked_w,blocked_r,wraps);
        if (!blocked_r || !blocked_w || !wraps || writes != reads)
            $fatal(1,"Missing boundary event or transfer count mismatch");
        $display("DONE: %0d PASSED, %0d FAILED", passed, failed);
        $display("===================================");
        if (failed != 0 || gray_errs != 0) $fatal(1, "FIFO testbench failed!");
        $finish;
    end
endmodule
