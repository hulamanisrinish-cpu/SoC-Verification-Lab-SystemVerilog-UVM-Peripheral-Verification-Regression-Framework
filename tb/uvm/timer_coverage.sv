// Functional coverage collected from the monitor stream.
class timer_coverage extends uvm_subscriber #(apb_item);
  `uvm_component_utils(timer_coverage)
  virtual apb_if vif;
  apb_item cur;
  bit irq_now;

  covergroup cg;
    option.per_instance = 1;
    cp_addr: coverpoint cur.addr {
      bins ctrl = {8'h00}; bins status = {8'h04}; bins load = {8'h08};
      bins count = {8'h0C}; bins scratch = {8'h10};
      bins unaligned = {[8'h01:8'h03]}; bins oob = {[8'h14:8'hFF]};
    }
    cp_rw:    coverpoint cur.write { bins rd = {0}; bins wr = {1}; }
    cp_err:   coverpoint cur.slverr { bins ok = {0}; bins err = {1}; }
    cp_load:  coverpoint cur.wdata iff (cur.write && cur.addr == 8'h08) {
      bins zero = {0}; bins one = {1}; bins lo = {[2:31]}; bins hi = {[32:$]};
    }
    cp_ctrl:  coverpoint cur.wdata[1:0] iff (cur.write && cur.addr == 8'h00) {
      bins off = {0}; bins en_only = {1}; bins irq_only = {2}; bins en_irq = {3};
    }
    cp_w1c:   coverpoint (cur.write && cur.addr == 8'h04 && cur.wdata[1]) { bins w1c = {1}; }
    cp_irq:   coverpoint irq_now { bins low = {0}; bins high = {1}; }
    x_addr_rw:  cross cp_addr, cp_rw;
    x_addr_err: cross cp_addr, cp_err {
      // a valid register can never error; an invalid one must always error
      ignore_bins valid_no_err = binsof(cp_err.err) &&
        (binsof(cp_addr.ctrl) || binsof(cp_addr.status) || binsof(cp_addr.load) ||
         binsof(cp_addr.count) || binsof(cp_addr.scratch));
      ignore_bins invalid_ok = binsof(cp_err.ok) &&
        (binsof(cp_addr.unaligned) || binsof(cp_addr.oob));
    }
    x_w1c_irq:  cross cp_w1c, cp_irq;
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cg = new();
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(virtual apb_if)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "virtual interface not set for timer_coverage")
  endfunction

  function void write(apb_item t);
    cur = t;
    irq_now = vif.irq;
    cg.sample();
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COV", $sformatf("functional coverage = %0.1f%%", cg.get_inst_coverage()), UVM_LOW)
  endfunction
endclass
