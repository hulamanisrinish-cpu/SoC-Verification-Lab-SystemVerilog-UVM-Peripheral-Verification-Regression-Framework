`timescale 1ns/1ps
module uvm_tb_top;
  import uvm_pkg::*;
  import timer_pkg::*;
  `include "uvm_macros.svh"

  logic pclk = 0, presetn = 0;
  always #5 pclk = ~pclk;

  initial begin
    repeat (5) @(posedge pclk);
    presetn = 1;
  end

  apb_if #(8) bus (.pclk(pclk), .presetn(presetn));

  timer_periph #(.ADDR_W(8)) dut (
    .pclk(pclk), .presetn(presetn),
    .psel(bus.psel), .penable(bus.penable), .pwrite(bus.pwrite),
    .paddr(bus.paddr), .pwdata(bus.pwdata), .prdata(bus.prdata),
    .pready(bus.pready), .pslverr(bus.pslverr), .irq(bus.irq)
  );

  bind timer_periph timer_assertions #(.ADDR_W(8)) u_sva (.*);

  initial begin
    uvm_config_db #(virtual apb_if)::set(null, "*", "vif", bus);
    if ($test$plusargs("WAVES")) begin
      $dumpfile("waves.vcd");
      $dumpvars(0, uvm_tb_top);
    end
    run_test();                      // +UVM_TESTNAME=<test>
  end

  initial begin #100ms; `uvm_fatal("TIMEOUT", "global timeout") end
endmodule
