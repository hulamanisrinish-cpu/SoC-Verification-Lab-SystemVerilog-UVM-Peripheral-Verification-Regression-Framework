`timescale 1ns/1ps
// APB3 interface.
// Signals are driven by the testbench with blocking assignments 1 ns after
// the clock edge and sampled at the clock edge, so no clocking block is needed.
//
// The "cap_*" registers are an edge-sampled copy of the bus. They exist so a
// class-based testbench on Verilator (which can hang when a class reads a
// combinational DUT output through a virtual interface) can read registered
// values. UVM simulators can ignore them and sample the raw signals.
interface apb_if #(parameter int ADDR_W = 8) (input logic pclk, input logic presetn);
  logic              psel;
  logic              penable;
  logic              pwrite;
  logic [ADDR_W-1:0] paddr;
  logic [31:0]       pwdata;
  logic [31:0]       prdata;
  logic              pready;
  logic              pslverr;
  logic              irq;

  // registered sample of the last clock edge
  logic              cap_valid;    // a transfer completed on that edge
  logic              cap_write;
  logic [ADDR_W-1:0] cap_addr;
  logic [31:0]       cap_wdata;
  logic [31:0]       cap_rdata;
  logic              cap_slverr;
  logic              irq_q;

  always_ff @(posedge pclk or negedge presetn) begin
    if (!presetn) begin
      cap_valid <= 1'b0; cap_write <= 1'b0; cap_addr <= '0;
      cap_wdata <= '0;   cap_rdata <= '0;   cap_slverr <= 1'b0;
      irq_q     <= 1'b0;
    end else begin
      cap_valid  <= psel & penable & pready;
      cap_write  <= pwrite;
      cap_addr   <= paddr;
      cap_wdata  <= pwdata;
      cap_rdata  <= prdata;
      cap_slverr <= pslverr;
      irq_q      <= irq;
    end
  end
endinterface
