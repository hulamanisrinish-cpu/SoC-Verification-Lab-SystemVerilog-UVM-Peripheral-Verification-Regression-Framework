`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// Protocol + design assertions, bound into timer_periph (see tb tops).
// -----------------------------------------------------------------------------
module timer_assertions #(parameter int ADDR_W = 8) (
  input logic              pclk, presetn,
  input logic              psel, penable, pwrite,
  input logic [ADDR_W-1:0] paddr,
  input logic [31:0]       pwdata, prdata,
  input logic              pready, pslverr, irq,
  // internals (bound by name)
  input logic              en, irq_en, irq_pend,
  input logic [31:0]       load, count
);

  // --- APB protocol -----------------------------------------------------------
  a_setup_then_access: assert property (@(posedge pclk) disable iff (!presetn) psel && !penable |=> psel && penable)
    else $error("[SVA] APB: access phase did not follow setup phase");

  a_no_penable_without_psel: assert property (@(posedge pclk) disable iff (!presetn) penable |-> psel)
    else $error("[SVA] APB: PENABLE high without PSEL");

  a_ctrl_stable: assert property (@(posedge pclk) disable iff (!presetn)
     psel && !penable |=> $stable(paddr) && $stable(pwrite) && $stable(pwdata))
    else $error("[SVA] APB: address/control changed between setup and access");

  // --- DUT behaviour ------------------------------------------------------------
  a_pslverr_only_in_access: assert property (@(posedge pclk) disable iff (!presetn) pslverr |-> psel && penable)
    else $error("[SVA] pslverr outside access phase");

  a_irq_definition: assert property (@(posedge pclk) disable iff (!presetn) irq == (irq_pend && irq_en))
    else $error("[SVA] irq != irq_pend & irq_en");

  a_no_x_outputs: assert property (@(posedge pclk) disable iff (!presetn) !$isunknown({prdata, pready, pslverr, irq}))
    else $error("[SVA] X/Z on DUT outputs");

  // while running with no reload event, COUNT must strictly decrement
  a_count_decrements: assert property (@(posedge pclk) disable iff (!presetn)
     en && $past(en) && $past(count) != 0 |-> count == $past(count) - 1)
    else $error("[SVA] COUNT did not decrement");

  c_irq_rise: cover property (@(posedge pclk) disable iff (!presetn) $rose(irq));
  c_slverr:   cover property (@(posedge pclk) disable iff (!presetn) pslverr);
endmodule
