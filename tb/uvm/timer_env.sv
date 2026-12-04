class timer_env extends uvm_env;
  `uvm_component_utils(timer_env)
  apb_agent        agent;
  timer_scoreboard scb;
  timer_coverage   cov;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    agent = apb_agent::type_id::create("agent", this);
    scb   = timer_scoreboard::type_id::create("scb", this);
    cov   = timer_coverage::type_id::create("cov", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    agent.mon.ap.connect(scb.imp);
    agent.mon.ap.connect(cov.analysis_export);
  endfunction
endclass
