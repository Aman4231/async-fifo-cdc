// Enable with +define+FIFO_SVA in simulators with concurrent SVA support.
// Each pointer is checked in its source domain. Synchronized samples can skip steps.
`ifdef FIFO_SVA
module fifo_properties #(parameter int W=4) (
    input logic wr_clk,rd_clk,wr_rst,rd_rst,wr_en,rd_en,full,empty,
    input logic [W-1:0] wr_gray,rd_gray,wr_bin,rd_bin
);
    write_hold: assert property (@(posedge wr_clk) disable iff(wr_rst)
        (!wr_en || full) |=> $stable(wr_bin));
    read_hold: assert property (@(posedge rd_clk) disable iff(rd_rst)
        (!rd_en || empty) |=> $stable(rd_bin));
    write_step: assert property (@(posedge wr_clk) disable iff(wr_rst)
        wr_en && !full |=> wr_bin == ($past(wr_bin)+1'b1) &&
                            $onehot(wr_gray ^ $past(wr_gray)));
    read_step: assert property (@(posedge rd_clk) disable iff(rd_rst)
        rd_en && !empty |=> rd_bin == ($past(rd_bin)+1'b1) &&
                             $onehot(rd_gray ^ $past(rd_gray)));
    write_reset: assert property (@(posedge wr_clk) wr_rst |=> wr_bin==0 && !full);
    read_reset: assert property (@(posedge rd_clk) rd_rst |=> rd_bin==0 && empty);
    overflow_attempt: cover property (@(posedge wr_clk) disable iff(wr_rst) wr_en && full);
    underflow_attempt: cover property (@(posedge rd_clk) disable iff(rd_rst) rd_en && empty);
endmodule

bind async_fifo fifo_properties #(.W(ADDR_BITS+1)) checks(
    .wr_clk(wr_clk),.rd_clk(rd_clk),.wr_rst(wr_rst),.rd_rst(rd_rst),
    .wr_en(wr_en),.rd_en(rd_en),.full(full),.empty(empty),
    .wr_gray(wr_gray),.rd_gray(rd_gray),.wr_bin(wr_bin),.rd_bin(rd_bin));
`endif

