// Reference model + checker. Predicts register state from observed bus writes
// and compares every read. Time-dependent fields (COUNT, STATUS.IRQ_PEND) are
// masked here; the timing behaviour is covered by the assertions and by
// irq_seq's cycle-accurate period check.
class timer_scoreboard extends uvm_scoreboard;
  `uvm_component_utils(timer_scoreboard)
  uvm_analysis_imp #(apb_item, timer_scoreboard) imp;

  bit [31:0] m_ctrl, m_load, m_scratch;
  int unsigned n_checks, n_errors;

  localparam bit [7:0] A_CTRL = 8'h00, A_STATUS = 8'h04, A_LOAD = 8'h08,
                       A_COUNT = 8'h0C, A_SCRATCH = 8'h10;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    imp = new("imp", this);
  endfunction

  function bit addr_valid(bit [7:0] a);
    return a inside {A_CTRL, A_STATUS, A_LOAD, A_COUNT, A_SCRATCH};
  endfunction

  function void write(apb_item t);
    n_checks++;
    if (t.slverr !== !addr_valid(t.addr)) begin
      n_errors++;
      `uvm_error("SCB", $sformatf("PSLVERR=%0b but addr_valid=%0b : %s",
                                  t.slverr, addr_valid(t.addr), t.convert2string()))
    end
    if (!addr_valid(t.addr)) return;

    if (t.write) begin
      case (t.addr)
        A_CTRL:    m_ctrl    = t.wdata & 32'h3;
        A_LOAD:    m_load    = t.wdata;
        A_SCRATCH: m_scratch = t.wdata;
        default: ;                       // STATUS (W1C), COUNT (RO)
      endcase
    end else begin
      bit [31:0] exp, mask = 32'hFFFF_FFFF;
      bit        check = 1;
      case (t.addr)
        A_CTRL:    exp = m_ctrl;
        A_STATUS:  begin exp = {30'b0, 1'b0, m_ctrl[0]}; mask = 32'hFFFF_FFFD; end
        A_LOAD:    exp = m_load;
        A_SCRATCH: exp = m_scratch;
        default:   check = 0;            // COUNT
      endcase
      if (check && ((t.rdata & mask) !== (exp & mask))) begin
        n_errors++;
        `uvm_error("SCB", $sformatf("read mismatch exp=0x%08h : %s", exp, t.convert2string()))
      end
    end
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("SCB", $sformatf("checks=%0d errors=%0d", n_checks, n_errors), UVM_LOW)
  endfunction
endclass
