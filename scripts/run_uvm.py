#!/usr/bin/env python3
"""Run the UVM testbench on a commercial simulator.

  python3 scripts/run_uvm.py --sim questa --test rand_test --seed 7
  python3 scripts/run_uvm.py --sim questa --all --seeds 5      # mini regression

Simulators: questa (vlog/vsim), vcs, xcelium (xrun). UVM is built into each.
Exit status is non-zero if any run has UVM_ERROR/UVM_FATAL, assertion failures,
or does not print TEST PASSED.
"""
import argparse, re, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ["rtl/apb_if.sv", "rtl/timer_periph.sv", "rtl/apb_assertions.sv",
       "tb/uvm/timer_pkg.sv", "tb/uvm/uvm_tb_top.sv"]
TESTS = ["smoke_test", "reg_test", "bad_addr_test", "irq_test", "rand_test", "full_test"]


def cmds(sim, test, seed, defines):
    d = [f"+define+{x}" for x in defines]
    if sim == "questa":
        return [["vlib", "work"],
                ["vlog", "-sv", "-timescale", "1ns/1ps", "+incdir+tb/uvm", "+cover=bcesfx", *d, *SRC],
                ["vsim", "-c", "-sv_seed", str(seed), f"+UVM_TESTNAME={test}", "-coverage",
                 "-voptargs=+acc", "uvm_tb_top", "-do",
                 "coverage save -onexit cov.ucdb; run -all; quit -f"]]
    if sim == "vcs":
        return [["vcs", "-sverilog", "-full64", "-ntb_opts", "uvm-1.2", "-timescale=1ns/1ps",
                 "+incdir+tb/uvm", "-cm", "line+cond+fsm+tgl+assert", *d, *SRC, "-o", "simv"],
                ["./simv", f"+UVM_TESTNAME={test}", f"+ntb_random_seed={seed}", "-cm",
                 "line+cond+fsm+tgl+assert"]]
    if sim == "xcelium":
        return [["xrun", "-uvm", "-sv", "-timescale", "1ns/1ps", "+incdir+tb/uvm", "-coverage", "all",
                 f"+UVM_TESTNAME={test}", "-svseed", str(seed), "-access", "+rwc", *d, *SRC,
                 "-top", "uvm_tb_top"]]
    sys.exit(f"unknown simulator {sim}")


def run(sim, test, seed, defines):
    log = ""
    for c in cmds(sim, test, seed, defines):
        p = subprocess.run(c, cwd=ROOT, capture_output=True, text=True)
        log += p.stdout + p.stderr
        if p.returncode != 0 and c[0] in ("vlog", "vcs", "vlib"):
            print(log); sys.exit(f"compile failed: {' '.join(c)}")
    (ROOT / "regress_results").mkdir(exist_ok=True)
    (ROOT / "regress_results" / f"uvm_{test}_s{seed}.log").write_text(log)
    errs = [l for l in log.splitlines()
            if re.search(r"UVM_(ERROR|FATAL) (?!:)|Assertion .*failed|\[SVA\]", l)]
    counts = re.findall(r"UVM_(?:ERROR|FATAL)\s*:\s*(\d+)", log)
    ok = "TEST PASSED" in log and not errs and all(int(c) == 0 for c in counts)
    return ok, errs, log


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--sim", default="questa", choices=["questa", "vcs", "xcelium"])
    ap.add_argument("--test", default="rand_test")
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--seeds", type=int, default=1)
    ap.add_argument("--define", action="append", default=[])
    a = ap.parse_args()
    tests = TESTS if a.all else [a.test]
    bad = 0
    for t in tests:
        for s in range(a.seed, a.seed + a.seeds):
            ok, errs, _ = run(a.sim, t, s, a.define)
            print(f"{'PASS' if ok else 'FAIL'}  {t:14s} seed={s}")
            for e in errs[:3]:
                print("      ", e.strip())
            bad += not ok
    sys.exit(1 if bad else 0)
