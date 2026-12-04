`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// timer_periph : APB3 slave - down-counting timer with interrupt
//
// Register map (word aligned, see docs/regmap.md)
//   0x00 CTRL    RW   [0] EN   [1] IRQ_EN
//   0x04 STATUS  RW   [0] RUNNING (RO, mirrors EN)  [1] IRQ_PEND (W1C)
//   0x08 LOAD    RW   reload value
//   0x0C COUNT   RO   current count (writes ignored)
//   0x10 SCRATCH RW   general purpose
// Any other address -> PSLVERR on the access phase, no state change.
//
// Timer: on EN 0->1 COUNT <= LOAD. While EN, COUNT decrements every cycle;
// when COUNT==0, IRQ_PEND is set and COUNT reloads. Period = LOAD+1 cycles.
// If a W1C and a timer event hit the same cycle, the timer event wins.
// Compile with -DBUG_NO_ERR / -DBUG_W1C / -DBUG_LOAD_MSB to inject known bugs
// and prove the testbench catches them (see `make mutants`).
// -----------------------------------------------------------------------------
module timer_periph #(
  parameter int ADDR_W = 8
) (
  input  logic              pclk,
  input  logic              presetn,
  input  logic              psel,
  input  logic              penable,
  input  logic              pwrite,
  input  logic [ADDR_W-1:0] paddr,
  input  logic [31:0]       pwdata,
  output logic [31:0]       prdata,
  output logic              pready,
  output logic              pslverr,
  output logic              irq
);
  localparam logic [ADDR_W-1:0] A_CTRL    = 'h00;
  localparam logic [ADDR_W-1:0] A_STATUS  = 'h04;
  localparam logic [ADDR_W-1:0] A_LOAD    = 'h08;
  localparam logic [ADDR_W-1:0] A_COUNT   = 'h0C;
  localparam logic [ADDR_W-1:0] A_SCRATCH = 'h10;

  logic        en, irq_en, irq_pend;
  logic [31:0] load, count, scratch;

  logic addr_ok, access, wr_en;

  always_comb begin
    case (paddr)
      A_CTRL, A_STATUS, A_LOAD, A_COUNT, A_SCRATCH: addr_ok = 1'b1;
      default:                                      addr_ok = 1'b0;
    endcase
  end

  assign pready  = 1'b1;                       // zero wait-state
  assign access  = psel & penable;
  assign wr_en   = access & pwrite & addr_ok;
`ifdef BUG_NO_ERR
  assign pslverr = 1'b0;                       // injected bug: no error response
`else
  assign pslverr = access & ~addr_ok;
`endif
  assign irq     = irq_pend & irq_en;

  // read mux
  always_comb begin
    prdata = '0;
    if (psel & ~pwrite) begin
      case (paddr)
        A_CTRL:    prdata = {30'b0, irq_en, en};
        A_STATUS:  prdata = {30'b0, irq_pend, en};
        A_LOAD:    prdata = load;
        A_COUNT:   prdata = count;
        A_SCRATCH: prdata = scratch;
        default:   prdata = '0;
      endcase
    end
  end

  always_ff @(posedge pclk or negedge presetn) begin
    if (!presetn) begin
      en       <= 1'b0;
      irq_en   <= 1'b0;
      irq_pend <= 1'b0;
      load     <= '0;
      count    <= '0;
      scratch  <= '0;
    end else begin
      // register writes
      if (wr_en) begin
        case (paddr)
          A_CTRL:    begin en <= pwdata[0]; irq_en <= pwdata[1]; end
`ifdef BUG_W1C
          A_STATUS:  irq_pend <= 1'b0;                   // injected bug: not W1C
`else
          A_STATUS:  if (pwdata[1]) irq_pend <= 1'b0;   // W1C
`endif
`ifdef BUG_LOAD_MSB
          A_LOAD:    load    <= {1'b0, pwdata[30:0]};   // injected bug: MSB lost
`else
          A_LOAD:    load    <= pwdata;
`endif
          A_SCRATCH: scratch <= pwdata;
          default: ;                                     // COUNT: RO
        endcase
      end

      // timer core (later assignments win -> timer event beats W1C)
      if (en) begin
        if (count == 0) begin
          irq_pend <= 1'b1;
          count    <= load;
        end else begin
          count <= count - 1'b1;
        end
      end

      // enable rising edge loads the counter
      if (wr_en && paddr == A_CTRL && pwdata[0] && !en)
        count <= load;
    end
  end
endmodule
