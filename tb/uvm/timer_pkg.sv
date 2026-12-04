`timescale 1ns/1ps
package timer_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  `include "apb_item.sv"
  `include "apb_agent.sv"
  `include "timer_scoreboard.sv"
  `include "timer_coverage.sv"
  `include "timer_env.sv"
  `include "timer_seqs.sv"
  `include "timer_tests.sv"
endpackage
