#!/usr/bin/env python3
"""Statically elaborate the UVM testbench with the open-source slang compiler.

No commercial simulator needed: this catches syntax / type / elaboration errors
in tb/uvm (it does NOT run simulation). Used in CI.

  pip install pyslang
  python3 scripts/check_uvm_syntax.py [path/to/uvm-core/src]
"""
import subprocess, sys
from pathlib import Path
import pyslang as ps

ROOT = Path(__file__).resolve().parent.parent
uvm_src = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build" / "uvm-core" / "src"
if not uvm_src.exists():
    subprocess.run(["git", "clone", "--depth", "1",
                    "https://github.com/accellera-official/uvm-core.git",
                    str(ROOT / "build" / "uvm-core")], check=True)

d = ps.driver.Driver()
d.addStandardArgs()
args = (f"slang -I {uvm_src} -I tb/uvm --timescale 1ns/1ps {uvm_src}/uvm_pkg.sv "
        "rtl/apb_if.sv rtl/timer_periph.sv rtl/apb_assertions.sv "
        "tb/uvm/timer_pkg.sv tb/uvm/uvm_tb_top.sv --top uvm_tb_top "
        "-Wno-unknown-escape-code")
import os; os.chdir(ROOT)
assert d.parseCommandLine(args) and d.processOptions() and d.parseAllSources()
comp = d.createCompilation()
d.reportCompilation(comp, False)
errors = [x for x in comp.getAllDiagnostics() if x.isError()]
print(f"UVM elaboration: {len(errors)} error(s)")
sys.exit(1 if errors else 0)
