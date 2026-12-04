typedef uvm_sequencer #(apb_item) apb_sequencer;

// ------------------------------------------------------------------ driver
class apb_driver extends uvm_driver #(apb_item);
  `uvm_component_utils(apb_driver)
  virtual apb_if vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db #(virtual apb_if)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "virtual interface not set for apb_driver")
  endfunction

  task run_phase(uvm_phase phase);
    vif.psel <= 0; vif.penable <= 0; vif.pwrite <= 0; vif.paddr <= 0; vif.pwdata <= 0;
    wait (vif.presetn === 1'b1);
    @(posedge vif.pclk);
    forever begin
      seq_item_port.get_next_item(req);
      drive(req);
      seq_item_port.item_done();
    end
  endtask

  // Starts right after a clock edge. Non-blocking drives => race free.
  task drive(apb_item t);
    repeat (t.idle) @(posedge vif.pclk);
    // SETUP
    vif.psel <= 1; vif.penable <= 0; vif.pwrite <= t.write;
    vif.paddr <= t.addr; vif.pwdata <= t.wdata;
    @(posedge vif.pclk);
    // ACCESS
    vif.penable <= 1;
    do @(posedge vif.pclk); while (!vif.pready);
    t.rdata  = vif.prdata;
    t.slverr = vif.pslverr;
    vif.psel <= 0; vif.penable <= 0;   // a following item may override these in the same step
  endtask
endclass

// ----------------------------------------------------------------- monitor
class apb_monitor extends uvm_monitor;
  `uvm_component_utils(apb_monitor)
  virtual apb_if vif;
  uvm_analysis_port #(apb_item) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    ap = new("ap", this);
    if (!uvm_config_db #(virtual apb_if)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "virtual interface not set for apb_monitor")
  endfunction

  task run_phase(uvm_phase phase);
    forever begin
      @(posedge vif.pclk);
      if (vif.presetn && vif.psel && vif.penable && vif.pready) begin
        apb_item t = apb_item::type_id::create("mon_item");
        t.write  = vif.pwrite;
        t.addr   = vif.paddr;
        t.wdata  = vif.pwdata;
        t.rdata  = vif.prdata;
        t.slverr = vif.pslverr;
        `uvm_info("MON", t.convert2string(), UVM_HIGH)
        ap.write(t);
      end
    end
  endtask
endclass

// ------------------------------------------------------------------- agent
class apb_agent extends uvm_agent;
  `uvm_component_utils(apb_agent)
  apb_sequencer sqr;
  apb_driver    drv;
  apb_monitor   mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    mon = apb_monitor::type_id::create("mon", this);
    if (get_is_active() == UVM_ACTIVE) begin
      sqr = apb_sequencer::type_id::create("sqr", this);
      drv = apb_driver::type_id::create("drv", this);
    end
  endfunction

  function void connect_phase(uvm_phase phase);
    if (get_is_active() == UVM_ACTIVE) drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
