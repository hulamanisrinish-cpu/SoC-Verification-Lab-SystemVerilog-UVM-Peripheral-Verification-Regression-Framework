`timescale 1ns/1ps
module tb_top;
  import lite_pkg::*;

  logic pclk = 0, presetn = 0;
  always #5 pclk = ~pclk;

  apb_if #(ADDR_W) bus (.pclk(pclk), .presetn(presetn));

  timer_periph #(.ADDR_W(ADDR_W)) dut (
    .pclk(pclk), .presetn(presetn),
    .psel(bus.psel), .penable(bus.penable), .pwrite(bus.pwrite),
    .paddr(bus.paddr), .pwdata(bus.pwdata), .prdata(bus.prdata),
    .pready(bus.pready), .pslverr(bus.pslverr), .irq(bus.irq)
  );

  bind timer_periph timer_assertions #(.ADDR_W(ADDR_W)) u_sva (.*);

  // optional waveform dump:  +WAVES   (view with GTKWave)
  initial if ($test$plusargs("WAVES")) begin
    $dumpfile("waves.vcd");
    $dumpvars(0, tb_top);
  end

  string testname;
  env    e;
  tests  t;

  initial begin
    if (!$value$plusargs("TEST=%s", testname)) testname = "all";
    e = new(bus);
    t = new(e);
    e.start();
    repeat (4) @(posedge pclk);
    presetn = 1;
    repeat (2) @(posedge pclk);

    $display("[TB] running test '%s'", testname);
    t.run(testname);
    repeat (10) @(posedge pclk);

    e.cov.report();
    $display("[TB] checks=%0d errors=%0d", e.scb.checks, e.scb.errors);
    if (e.scb.errors == 0) $display("TEST PASSED : %s", testname);
    else                   $display("TEST FAILED : %s (%0d errors)", testname, e.scb.errors);
    $finish;
  end

  // global timeout
  initial begin
    #50_000_000;
    $display("TEST FAILED : timeout");
    $finish;
  end
endmodule
