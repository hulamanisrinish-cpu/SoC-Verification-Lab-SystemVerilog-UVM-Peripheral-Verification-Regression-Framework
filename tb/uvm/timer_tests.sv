class timer_base_test extends uvm_test;
  `uvm_component_utils(timer_base_test)
  timer_env env;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env = timer_env::type_id::create("env", this);
  endfunction

  // run one sequence on the agent sequencer
  task run_seq(timer_base_seq s, uvm_phase phase);
    phase.raise_objection(this);
    s.start(env.agent.sqr);
    repeat (10) @(posedge env.agent.drv.vif.pclk);
    phase.drop_objection(this);
  endtask

  function void report_phase(uvm_phase phase);
    uvm_report_server srv = uvm_report_server::get_server();
    if (srv.get_severity_count(UVM_ERROR) + srv.get_severity_count(UVM_FATAL) == 0)
      `uvm_info("RESULT", "TEST PASSED", UVM_NONE)
    else
      `uvm_info("RESULT", "TEST FAILED", UVM_NONE)
  endfunction
endclass

class smoke_test    extends timer_base_test;
  `uvm_component_utils(smoke_test)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  task run_phase(uvm_phase phase);
    reset_seq s = reset_seq::type_id::create("s"); run_seq(s, phase);
  endtask
endclass

class reg_test      extends timer_base_test;
  `uvm_component_utils(reg_test)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  task run_phase(uvm_phase phase);
    reg_walk_seq s = reg_walk_seq::type_id::create("s"); run_seq(s, phase);
  endtask
endclass

class bad_addr_test extends timer_base_test;
  `uvm_component_utils(bad_addr_test)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  task run_phase(uvm_phase phase);
    bad_addr_seq s = bad_addr_seq::type_id::create("s"); run_seq(s, phase);
  endtask
endclass

class irq_test      extends timer_base_test;
  `uvm_component_utils(irq_test)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  task run_phase(uvm_phase phase);
    irq_seq s = irq_seq::type_id::create("s"); run_seq(s, phase);
  endtask
endclass

class rand_test     extends timer_base_test;
  `uvm_component_utils(rand_test)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  task run_phase(uvm_phase phase);
    rand_seq s = rand_seq::type_id::create("s");
    void'($value$plusargs("NUM_ITEMS=%d", s.n));
    run_seq(s, phase);
  endtask
endclass

// everything back to back
class full_test     extends timer_base_test;
  `uvm_component_utils(full_test)
  function new(string n, uvm_component p); super.new(n, p); endfunction
  task run_phase(uvm_phase phase);
    reset_seq    s0 = reset_seq::type_id::create("s0");
    reg_walk_seq s1 = reg_walk_seq::type_id::create("s1");
    bad_addr_seq s2 = bad_addr_seq::type_id::create("s2");
    irq_seq      s3 = irq_seq::type_id::create("s3");
    rand_seq     s4 = rand_seq::type_id::create("s4");
    phase.raise_objection(this);
    s0.start(env.agent.sqr); s1.start(env.agent.sqr); s2.start(env.agent.sqr);
    s3.start(env.agent.sqr); s4.start(env.agent.sqr);
    repeat (10) @(posedge env.agent.drv.vif.pclk);
    phase.drop_objection(this);
  endtask
endclass
