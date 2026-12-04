// -----------------------------------------------------------------------------
// Sequences: one directed sequence per feature + a constrained-random one.
// -----------------------------------------------------------------------------
class timer_base_seq extends uvm_sequence #(apb_item);
  `uvm_object_utils(timer_base_seq)
  int unsigned errors;

  function new(string name = "timer_base_seq");
    super.new(name);
  endfunction

  task wr(bit [7:0] a, bit [31:0] d, int unsigned idle = 0);
    apb_item t = apb_item::type_id::create("wr");
    start_item(t);
    if (!t.randomize() with { write == 1; addr == a; wdata == d; idle == local::idle; })
      `uvm_fatal("RAND", "randomize failed")
    finish_item(t);
  endtask

  task rd(bit [7:0] a, output bit [31:0] d, input int unsigned idle = 0);
    apb_item t = apb_item::type_id::create("rd");
    start_item(t);
    if (!t.randomize() with { write == 0; addr == a; idle == local::idle; })
      `uvm_fatal("RAND", "randomize failed")
    finish_item(t);
    d = t.rdata;                         // driver fills the response in place
  endtask

  function void expect_eq(string what, bit [31:0] got, bit [31:0] exp);
    if (got !== exp) begin
      errors++;
      `uvm_error("SEQ", $sformatf("%s: got 0x%08h exp 0x%08h", what, got, exp))
    end
  endfunction
endclass

// ---- reset values -----------------------------------------------------------
class reset_seq extends timer_base_seq;
  `uvm_object_utils(reset_seq)
  bit [7:0] RESET_ADDRS[5] = '{8'h00, 8'h04, 8'h08, 8'h0C, 8'h10};
  function new(string name = "reset_seq"); super.new(name); endfunction
  task body();
    bit [31:0] d;
    foreach (RESET_ADDRS[i]) begin
      rd(RESET_ADDRS[i], d);
      expect_eq($sformatf("reset value @0x%02h", RESET_ADDRS[i]), d, 0);
    end
  endtask
endclass

// ---- walking ones / zeros, RO + reserved bits -------------------------------
class reg_walk_seq extends timer_base_seq;
  `uvm_object_utils(reg_walk_seq)
  function new(string name = "reg_walk_seq"); super.new(name); endfunction
  task body();
    bit [31:0] d;
    for (int i = 0; i < 32; i++) begin
      wr(8'h10, 32'h1 << i);   rd(8'h10, d); expect_eq("SCRATCH walk1", d, 32'h1 << i);
      wr(8'h08, ~(32'h1 << i)); rd(8'h08, d); expect_eq("LOAD walk0", d, ~(32'h1 << i));
    end
    wr(8'h0C, 32'hDEAD_BEEF); rd(8'h0C, d); expect_eq("COUNT is RO", d, 0);
    wr(8'h04, 32'h1);         rd(8'h04, d); expect_eq("RUNNING is RO", d, 0);
    wr(8'h00, 32'hFFFF_FFFF); rd(8'h00, d); expect_eq("CTRL reserved bits", d, 3);
    wr(8'h00, 0);
  endtask
endclass

// ---- invalid addresses: PSLVERR, no side effects ------------------------------
class bad_addr_seq extends timer_base_seq;
  `uvm_object_utils(bad_addr_seq)
  function new(string name = "bad_addr_seq"); super.new(name); endfunction
  task body();
    bit [31:0] d;
    wr(8'h10, 32'h1234_5678);
    for (int a = 0; a < 64; a++) begin
      wr(8'h14 + a, 32'hFFFF_FFFF);
      rd(8'h14 + a, d); expect_eq("invalid read data", d, 0);
    end
    wr(8'h02, 32'hFFFF_FFFF);
    rd(8'h10, d); expect_eq("SCRATCH untouched", d, 32'h1234_5678);
  endtask
endclass

// ---- interrupt: fire, W1C selectivity, mask ---------------------------------
class irq_seq extends timer_base_seq;
  `uvm_object_utils(irq_seq)
  function new(string name = "irq_seq"); super.new(name); endfunction
  task body();
    bit [31:0] d;
    int unsigned polls;
    wr(8'h08, 10);
    wr(8'h00, 32'h3);                          // EN | IRQ_EN
    do begin rd(8'h04, d); polls++; end while (!d[1] && polls < 50);
    expect_eq("IRQ_PEND set", d, 32'h3);
    wr(8'h04, 32'h1);                          // zero in bit1 -> must not clear
    rd(8'h04, d); expect_eq("W1C ignores 0", d, 32'h3);
    wr(8'h04, 32'h2);                          // W1C
    wr(8'h00, 32'h1);                          // mask irq, keep running
    wr(8'h00, 32'h0);
  endtask
endclass

// ---- constrained random -----------------------------------------------------
class rand_seq extends timer_base_seq;
  `uvm_object_utils(rand_seq)
  int unsigned n = 2000;
  function new(string name = "rand_seq"); super.new(name); endfunction
  task body();
    repeat (n) begin
      apb_item t = apb_item::type_id::create("t");
      start_item(t);
      if (!t.randomize()) `uvm_fatal("RAND", "randomize failed")
      finish_item(t);
    end
  endtask
endclass
