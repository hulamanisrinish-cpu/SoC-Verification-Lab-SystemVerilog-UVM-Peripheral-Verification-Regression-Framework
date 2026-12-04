// APB transaction. Constrained-random with weighted address / idle distributions.
class apb_item extends uvm_sequence_item;
  rand bit          write;
  rand bit [7:0]    addr;
  rand bit [31:0]   wdata;
  rand int unsigned idle;          // idle cycles before the transfer

  // response (filled by driver / monitor)
  bit [31:0]        rdata;
  bit               slverr;

  `uvm_object_utils_begin(apb_item)
    `uvm_field_int(write,  UVM_ALL_ON)
    `uvm_field_int(addr,   UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(wdata,  UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(rdata,  UVM_ALL_ON | UVM_HEX)
    `uvm_field_int(slverr, UVM_ALL_ON)
    `uvm_field_int(idle,   UVM_ALL_ON | UVM_NOCOMPARE)
  `uvm_object_utils_end

  constraint c_idle { idle dist {0 := 6, [1:3] := 3, [4:10] := 1}; }

  // ~85% valid, word-aligned registers, ~15% invalid
  constraint c_addr {
    addr dist { 8'h00 := 15, 8'h04 := 15, 8'h08 := 20, 8'h0C := 10, 8'h10 := 25,
                [8'h01:8'h03] :/ 3, [8'h14:8'hFF] :/ 12 };
  }

  // corner-heavy data; LOAD kept short (see c_load) so interrupts actually occur
  constraint c_data {
    wdata dist { 32'h0 := 2, 32'hFFFF_FFFF := 2, [32'h1:32'h28] :/ 3, [32'h29:32'hFFFF_FFFE] :/ 3 };
  }
  constraint c_load { (write && addr == 8'h08) -> wdata dist {[0:20] :/ 8, [21:32'hFFFF_FFFF] :/ 2}; }

  function new(string name = "apb_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("%s addr=0x%02h wdata=0x%08h rdata=0x%08h slverr=%0b",
                     write ? "WR" : "RD", addr, wdata, rdata, slverr);
  endfunction
endclass
