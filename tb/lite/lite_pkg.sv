`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// "Lite" class-based testbench (no UVM) so the whole flow runs on open-source
// simulators in CI. Mirrors the UVM architecture: txn / driver / monitor /
// scoreboard / coverage / tests. Randomisation uses $urandom (seed via the
// simulator's runtime seed option) because Verilator has limited constraint-solver support.
// -----------------------------------------------------------------------------
package lite_pkg;

  localparam int ADDR_W = 8;
  localparam logic [7:0] A_CTRL = 'h00, A_STATUS = 'h04, A_LOAD = 'h08,
                         A_COUNT = 'h0C, A_SCRATCH = 'h10;

  // ---------------------------------------------------------------- txn
  class apb_txn;
    bit          write;
    bit [7:0]    addr;
    bit [31:0]   wdata;
    bit [31:0]   rdata;
    bit          slverr;
    int unsigned idle;        // idle cycles before the transfer

    function string str();
      return $sformatf("%s addr=0x%02h wdata=0x%08h rdata=0x%08h slverr=%0b",
                       write ? "WR" : "RD", addr, wdata, rdata, slverr);
    endfunction
  endclass

  // ------------------------------------------------------------ coverage
  class coverage;
    // simple manual bins (covergroups are not available in Verilator)
    bit hit_reg_rd [6];       // 5 regs + invalid
    bit hit_reg_wr [6];
    bit hit_load_cls [4];     // 0, 1, small, large
    bit hit_slverr, hit_w1c_pending, hit_irq_seen, hit_back2back;
    int unsigned last_idle = 99;

    function int reg_idx(bit [7:0] a);
      case (a)
        A_CTRL: return 0; A_STATUS: return 1; A_LOAD: return 2;
        A_COUNT: return 3; A_SCRATCH: return 4; default: return 5;
      endcase
    endfunction

    function void sample(apb_txn t, bit irq_now);
      int i = reg_idx(t.addr);
      if (t.write) hit_reg_wr[i] = 1; else hit_reg_rd[i] = 1;
      if (t.slverr) hit_slverr = 1;
      if (t.write && t.addr == A_LOAD) begin
        if      (t.wdata == 0)      hit_load_cls[0] = 1;
        else if (t.wdata == 1)      hit_load_cls[1] = 1;
        else if (t.wdata < 32)      hit_load_cls[2] = 1;
        else                        hit_load_cls[3] = 1;
      end
      if (t.write && t.addr == A_STATUS && t.wdata[1] && irq_now) hit_w1c_pending = 1;
      if (irq_now) hit_irq_seen = 1;
      if (t.idle == 0) hit_back2back = 1;
    endfunction

    function void report();
      int total = 0, hit = 0;
      for (int i = 0; i < 6; i++) begin
        total += 2; hit += hit_reg_rd[i] + hit_reg_wr[i];
      end
      for (int i = 0; i < 4; i++) begin total++; hit += hit_load_cls[i]; end
      total += 4; hit += hit_slverr + hit_w1c_pending + hit_irq_seen + hit_back2back;
      $display("[COV] functional coverage = %0d / %0d bins (%0.1f%%)",
               hit, total, 100.0 * hit / total);
    endfunction
  endclass

  // ---------------------------------------------------------- scoreboard
  class scoreboard;
    // reference model state
    bit [31:0] m_ctrl, m_load, m_scratch;
    int unsigned errors, checks;
    coverage cov;
    virtual apb_if vif;

    function new(virtual apb_if v, coverage c);
      vif = v; cov = c;
    endfunction

    function void reset_model();
      m_ctrl = 0; m_load = 0; m_scratch = 0;
    endfunction

    function bit addr_valid(bit [7:0] a);
      return a inside {A_CTRL, A_STATUS, A_LOAD, A_COUNT, A_SCRATCH};
    endfunction

    function void err(string msg, apb_txn t);
      errors++;
      $display("[SCB] MISMATCH @%0t : %s | %s", $time, msg, t.str());
    endfunction

    // called by the monitor for every completed transfer
    function void write(apb_txn t);
      checks++;
      cov.sample(t, vif.irq_q);
      if (t.slverr !== !addr_valid(t.addr))
        err($sformatf("pslverr=%0b but addr_valid=%0b", t.slverr, addr_valid(t.addr)), t);
      if (!addr_valid(t.addr)) return;

      if (t.write) begin
        case (t.addr)
          A_CTRL:    m_ctrl    = t.wdata & 32'h3;
          A_LOAD:    m_load    = t.wdata;
          A_SCRATCH: m_scratch = t.wdata;
          default: ; // STATUS (W1C, unmodelled) / COUNT (RO)
        endcase
      end else begin
        bit [31:0] exp;
        bit        check = 1;
        case (t.addr)
          A_CTRL:    exp = m_ctrl;
          A_STATUS:  begin exp = {30'b0, 1'b0, m_ctrl[0]}; end
          A_LOAD:    exp = m_load;
          A_SCRATCH: exp = m_scratch;
          default:   check = 0;   // COUNT is time dependent
        endcase
        if (check) begin
          bit [31:0] mask = (t.addr == A_STATUS) ? 32'hFFFF_FFFD : 32'hFFFF_FFFF; // mask IRQ_PEND
          if ((t.rdata & mask) !== (exp & mask))
            err($sformatf("read data exp=0x%08h", exp), t);
        end
      end
    endfunction
  endclass

  // ------------------------------------------------------------- monitor
  class monitor;
    virtual apb_if vif;
    scoreboard     scb;
    function new(virtual apb_if v, scoreboard s); vif = v; scb = s; endfunction

    task run();
      forever begin
        @(posedge vif.pclk);
        // cap_* holds what the previous edge saw (registered, race-free)
        if (vif.cap_valid) begin
          apb_txn t = new();
          t.write  = vif.cap_write;
          t.addr   = vif.cap_addr;
          t.wdata  = vif.cap_wdata;
          t.rdata  = vif.cap_rdata;
          t.slverr = vif.cap_slverr;
          scb.write(t);
        end
      end
    endtask
  endclass

  // -------------------------------------------------------------- driver
  // Drives 1 ns after posedge (race-free vs. DUT sampling); samples at posedge.
  class driver;
    virtual apb_if vif;
    function new(virtual apb_if v); vif = v; endfunction

    task reset_bus();
      vif.psel = 0; vif.penable = 0; vif.pwrite = 0;
      vif.paddr = 0; vif.pwdata = 0;
      @(posedge vif.pclk); #1;           // park 1 ns after an edge
    endtask

    task drive(apb_txn t);
      repeat (t.idle) begin @(posedge vif.pclk); #1; end
      // SETUP phase
      vif.psel = 1; vif.penable = 0; vif.pwrite = t.write;
      vif.paddr = t.addr; vif.pwdata = t.wdata;
      @(posedge vif.pclk); #1;
      // ACCESS phase
      vif.penable = 1;
      @(posedge vif.pclk); #1;           // slave is zero-wait-state (pready == 1)
      t.rdata  = vif.cap_rdata;          // captured at the completing edge
      t.slverr = vif.cap_slverr;
      vif.psel = 0; vif.penable = 0;     // next drive() may re-assert immediately
    endtask
  endclass

  // ---------------------------------------------------------------- env
  class env;
    driver     drv;
    monitor    mon;
    scoreboard scb;
    coverage   cov;
    virtual apb_if vif;

    function new(virtual apb_if v);
      vif = v;
      cov = new();
      scb = new(v, cov);
      mon = new(v, scb);
      drv = new(v);
    endfunction

    task start();
      scb.reset_model();
      drv.reset_bus();
      fork mon.run(); join_none
    endtask

    // convenience API used by tests
    task write(bit [7:0] a, bit [31:0] d, int unsigned idle = 0);
      apb_txn t = new(); t.write = 1; t.addr = a; t.wdata = d; t.idle = idle;
      drv.drive(t);
    endtask

    task read(bit [7:0] a, output bit [31:0] d, input int unsigned idle = 0);
      apb_txn t = new(); t.write = 0; t.addr = a; t.idle = idle;
      drv.drive(t);
      d = t.rdata;
    endtask

    task expect_eq(string what, bit [31:0] got, bit [31:0] exp);
      if (got !== exp) begin
        scb.errors++;
        $display("[TEST] FAIL %s: got 0x%08h exp 0x%08h", what, got, exp);
      end
    endtask
  endclass

  // --------------------------------------------------------------- tests
  class tests;
    env e;
    function new(env e_); e = e_; endfunction

    task smoke();                       // reset values
      bit [31:0] d;
      e.read(A_CTRL, d);    e.expect_eq("CTRL reset", d, 0);
      e.read(A_STATUS, d);  e.expect_eq("STATUS reset", d, 0);
      e.read(A_LOAD, d);    e.expect_eq("LOAD reset", d, 0);
      e.read(A_COUNT, d);   e.expect_eq("COUNT reset", d, 0);
      e.read(A_SCRATCH, d); e.expect_eq("SCRATCH reset", d, 0);
    endtask

    task reg_rw();                      // walking ones + RO / invalid
      bit [31:0] d;
      for (int i = 0; i < 32; i++) begin
        e.write(A_SCRATCH, 32'h1 << i); e.read(A_SCRATCH, d); e.expect_eq("SCRATCH walk1", d, 32'h1 << i);
        e.write(A_LOAD,    ~(32'h1 << i)); e.read(A_LOAD, d); e.expect_eq("LOAD walk0", d, ~(32'h1 << i));
      end
      e.write(A_COUNT, 32'hDEAD_BEEF); e.read(A_COUNT, d); e.expect_eq("COUNT RO", d, 0);
      e.write(A_STATUS, 32'h1);        e.read(A_STATUS, d); e.expect_eq("STATUS RUNNING is RO", d, 0);
      e.write(A_CTRL, 32'hFFFF_FFFF);  e.read(A_CTRL, d);   e.expect_eq("CTRL masks reserved", d, 3);
      e.write(A_CTRL, 0);
    endtask

    task bad_addr();                    // error response, no side effects
      bit [31:0] d;
      e.write(A_SCRATCH, 32'h1234_5678);
      for (int a = 0; a < 64; a++) begin
        bit [7:0] ad = 8'h14 + a;
        e.write(ad, 32'hFFFF_FFFF);
        e.read(ad, d);
        e.expect_eq("invalid read data", d, 0);
      end
      e.write(8'h02, 32'hFFFF_FFFF);   // unaligned
      e.read(A_SCRATCH, d); e.expect_eq("SCRATCH untouched", d, 32'h1234_5678);
    endtask

    // wait up to n cycles for a rising edge of irq (waits for low first so a
    // stale high from a just-cleared interrupt is not mistaken for a new one)
    task wait_irq(int n, output int cyc);
      cyc = -1;
      for (int i = 0; i < n; i++) begin
        bit prev = e.vif.irq_q;
        @(posedge e.vif.pclk);
        if (!prev && e.vif.irq_q) begin cyc = i; return; end
      end
    endtask

    task timer_irq();
      bit [31:0] d;
      int cyc, t0, t1, t2;
      e.write(A_LOAD, 10);
      e.write(A_CTRL, 32'h3);                 // EN | IRQ_EN
      wait_irq(100, cyc);
      if (cyc < 0) begin e.scb.errors++; $display("[TEST] FAIL: irq never fired"); return; end
      e.read(A_STATUS, d); e.expect_eq("STATUS pend+run", d, 32'h3);
      e.write(A_STATUS, 32'h1);               // writing 0 to IRQ_PEND must NOT clear it
      e.read(A_STATUS, d); e.expect_eq("W1C ignores zero bit", d, 32'h3);
      // period check: LOAD=10 -> irq every 11 cycles (clear, then time 3 rising edges)
      e.write(A_STATUS, 32'h2);
      wait_irq(100, cyc); t0 = $time / 10;
      e.write(A_STATUS, 32'h2);
      wait_irq(100, cyc); t1 = $time / 10;
      e.write(A_STATUS, 32'h2);
      wait_irq(100, cyc); t2 = $time / 10;
      if (cyc < 0 || (t1 - t0) != 11 || (t2 - t1) != 11) begin
        e.scb.errors++;
        $display("[TEST] FAIL: irq period %0d / %0d cycles, expected 11", t1 - t0, t2 - t1);
      end
      // disable irq -> line drops while pend stays latched
      e.write(A_CTRL, 32'h1);
      @(posedge e.vif.pclk); @(posedge e.vif.pclk);
      if (e.vif.irq_q !== 1'b0) begin e.scb.errors++; $display("[TEST] FAIL: irq should be masked"); end
      e.write(A_CTRL, 0);
    endtask

    task load_corner();                 // LOAD = 0 and 1
      int cyc;
      e.write(A_LOAD, 0); e.write(A_CTRL, 32'h3);
      wait_irq(10, cyc);
      if (cyc < 0) begin e.scb.errors++; $display("[TEST] FAIL: no irq with LOAD=0"); end
      e.write(A_CTRL, 0); e.write(A_STATUS, 32'h2);
      e.write(A_LOAD, 1); e.write(A_CTRL, 32'h3);
      repeat (6) @(posedge e.vif.pclk);
      e.write(A_CTRL, 0); e.write(A_STATUS, 32'h2);
    endtask

    task rand_stress(int n = 2000);
      bit [31:0] d;
      for (int i = 0; i < n; i++) begin
        bit [7:0]  a;
        bit [31:0] wd;
        int        sel = $urandom_range(0, 99);
        // address distribution: 85% valid regs, 15% invalid
        if (sel < 85) begin
          bit [7:0] regs [5] = '{A_CTRL, A_STATUS, A_LOAD, A_COUNT, A_SCRATCH};
          a = regs[$urandom_range(0, 4)];
        end else a = $urandom_range(0, 255);
        // data distribution: corner values + random; keep LOAD short so irqs happen
        case ($urandom_range(0, 3))
          0: wd = 0;
          1: wd = 32'hFFFF_FFFF;
          2: wd = $urandom_range(0, 40);
          default: wd = $urandom;
        endcase
        if (a == A_LOAD && $urandom_range(0, 3) != 0) wd = $urandom_range(0, 20);
        if ($urandom_range(0, 1)) e.write(a, wd, ($urandom_range(0, 3) == 0) ? 0 : $urandom_range(0, 3));
        else                      e.read(a, d,   ($urandom_range(0, 3) == 0) ? 0 : $urandom_range(0, 3));
      end
    endtask

    task run(string name);
      case (name)
        "smoke":       smoke();
        "reg_rw":      reg_rw();
        "bad_addr":    bad_addr();
        "timer_irq":   timer_irq();
        "load_corner": load_corner();
        "rand_stress": rand_stress();
        "all": begin smoke(); reg_rw(); bad_addr(); timer_irq(); load_corner(); rand_stress(); end
        default: begin e.scb.errors++; $display("[TEST] unknown test '%s'", name); end
      endcase
    endtask
  endclass
endpackage
