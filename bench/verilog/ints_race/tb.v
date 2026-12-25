// Standalone reproducer: an INTS read clears the register, and that clear wins over a flag
// set on the same clock. So an interrupt that arrives on the clock the read takes effect is
// neither returned by that read nor kept for the next one, and int_o never rises.
// Each pass resets the core, enables the CRAC write-done interrupt and writes CRAC (no codec
// needed: the write is done at the end of its frame). The first pass finds the clock of the
// done pulse; the others read INTS so that the read clears it a few clocks before, on, and
// after that clock, then read INTS again and look at int_o.
`timescale 1ns/1ps

module tb;
  reg clk = 0, rst = 0;
  always #5 clk = ~clk;

  integer t = 0;                                   // clocks since this pass left reset
  always @(posedge clk) t <= rst ? t + 1 : 0;
  wire bit_clk = t[2];                             // 8 clocks a bit

  reg [31:0] adr = 0, dat = 0; reg cyc = 0, we = 0;
  wire [31:0] q; wire ack, irq;
  ac97_top dut(.clk_i(clk), .rst_i(rst), .wb_data_i(dat), .wb_data_o(q), .wb_addr_i(adr),
               .wb_sel_i(4'hf), .wb_we_i(we), .wb_cyc_i(cyc), .wb_stb_i(cyc), .wb_ack_o(ack),
               .wb_err_o(), .int_o(irq), .dma_req_o(), .dma_ack_i(9'h0), .suspended_o(),
               .bit_clk_pad_i(bit_clk), .sync_pad_o(), .sdata_pad_o(), .sdata_pad_i(1'b0),
               .ac97_reset_pad_o_());

  localparam CRAC = 32'h10, INTM = 32'h14, INTS = 32'h18;

  task wbw(input [31:0] a, input [31:0] d);        // one WISHBONE write
    begin
      @(posedge clk); adr <= a; dat <= d; we <= 1; cyc <= 1;
      @(posedge clk); while (!ack) @(posedge clk);
      cyc <= 0; we <= 0;
    end
  endtask
  task wbr(input [31:0] a, output [31:0] d);       // one WISHBONE read
    begin
      @(posedge clk); adr <= a; we <= 0; cyc <= 1;
      @(posedge clk); while (!ack) @(posedge clk);
      d = q; cyc <= 0;
    end
  endtask

  integer done, clear;                             // clock of the done pulse, of the INTS clear
  always @(posedge clk) begin
    if (dut.crac_wr_done && done < 0) done = t;
    if (dut.rf_re && adr == INTS && clear < 0) clear = t;
  end

  // one pass: read INTS starting at clock "at" (none if negative), then again 3 frames later
  task pass(input integer at, output [31:0] d1, output [31:0] d2, output i);
    begin
      rst <= 0; repeat (10) @(posedge clk); rst <= 1;
      done = -1; clear = -1; d1 = 0;
      wbw(INTM, 32'h2);                            // enable the CRAC write-done interrupt
      while (t < 1000) @(posedge clk);
      wbw(CRAC, 32'h0002_0000);                    // write codec register 02
      if (at >= 0) begin
        while (t < at) @(posedge clk);
        wbr(INTS, d1);
      end
      repeat (3 * 256 * 8) @(posedge clk);
      i = irq;
      wbr(INTS, d2);
    end
  endtask

  integer k, d0, lost;
  reg [31:0] d1, d2; reg i;
  initial begin
    pass(-1, d1, d2, i);
    d0 = done;
    $display("done pulse at clock %0d; no early read: INTS %h, int_o %0d", d0, d2, i);
    lost = 0;
    for (k = -7; k <= 1; k = k + 1) begin
      pass(d0 + k, d1, d2, i);
      $display("INTS cleared %2d clocks from the done pulse: read %h, then %h, int_o %0d%0s",
               clear - done, d1, d2, i, d1[1] | d2[1] ? "" : "  LOST");
      if (!(d1[1] | d2[1])) lost = lost + 1;
    end
    $display("%0d of 9 passes lost the interrupt", lost);
    $finish;
  end
endmodule
