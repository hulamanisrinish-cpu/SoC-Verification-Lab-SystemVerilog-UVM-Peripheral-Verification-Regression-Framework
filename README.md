# SoC Verification Lab — APB Timer, SystemVerilog + UVM

**A self-checking APB3 peripheral verification environment with two interchangeable testbenches: a class-based flow that runs on open-source Verilator in CI, and a UVM flow for Questa / VCS / Xcelium.**

[![ci](https://github.com/hulamanisrinish-cpu/SoC-Verification-Lab-SystemVerilog-UVM-Peripheral-Verification-Regression-Framework/actions/workflows/ci.yml/badge.svg)](https://github.com/hulamanisrinish-cpu/SoC-Verification-Lab-SystemVerilog-UVM-Peripheral-Verification-Regression-Framework/actions/workflows/ci.yml)
[![license: MIT](https://img.shields.io/badge/license-MIT-3da639.svg)](LICENSE)
[![Verilator](https://img.shields.io/badge/Verilator-5.054-blue.svg)](https://www.veripool.org/verilator/)
[![SystemVerilog](https://img.shields.io/badge/SystemVerilog-UVM_1.2-7c3aed.svg)](tb/uvm)
[![dashboard](https://img.shields.io/badge/dashboard-live-38bdf8.svg)](https://hulamanisrinish-cpu.github.io/SoC-Verification-Lab-SystemVerilog-UVM-Peripheral-Verification-Regression-Framework/)
[![last commit](https://img.shields.io/github/last-commit/hulamanisrinish-cpu/SoC-Verification-Lab-SystemVerilog-UVM-Peripheral-Verification-Regression-Framework.svg)](https://github.com/hulamanisrinish-cpu/SoC-Verification-Lab-SystemVerilog-UVM-Peripheral-Verification-Regression-Framework/commits/main)

![Verification environment architecture: tests drive sequences into a sequencer and driver, through an APB interface to timer_periph, with bound SVA, a monitor feeding a scoreboard and functional coverage](docs/img/architecture.png)

**What this is.** A complete verification environment for a small SoC peripheral: RTL, an APB3 interface, bound SystemVerilog assertions, a self-checking reference model, a 20-bin functional coverage model, constrained-random stimulus and a mutation-test harness that proves the checker actually checks something.

**Why it matters for an ASIC verification role.** It demonstrates the parts of the job that are easy to claim and hard to prove: a checker that fails when the RTL is wrong (3/3 injected bugs caught), coverage that is measured rather than asserted, a regression that runs the same seed deterministically, and a debug path from a failing seed to an annotated waveform — all reproducible with one command on a machine with no commercial EDA licences.

---

## Table of contents

1. [Highlights](#highlights)
2. [Architecture](#architecture)
3. [DUT and register map](#dut-and-register-map)
4. [Verification plan](#verification-plan)
5. [Quick start](#quick-start)
6. [UVM flow](#uvm-flow)
7. [Regression, dashboard and CI](#regression-dashboard-and-ci)
8. [Mutation testing](#mutation-testing)
9. [Waveform debug walkthrough](#waveform-debug-walkthrough)
10. [Project structure](#project-structure)
11. [Design decisions and known limitations](#design-decisions-and-known-limitations)
12. [Roadmap](#roadmap)
13. [Contributing](#contributing)
14. [License](#license)
15. [Citation](#citation)
16. [Author](#author)

---

## Highlights

Every number below was produced by running the commands in this repository on
the machine described in the note at the end of this section.

| Metric | Result | How it was measured |
|---|---|---|
| Regression | **30 / 30 passed** (6 tests × 5 seeds) | `make regress` |
| Functional coverage | **20 bins, 100 % in the best single run** (`rand_stress` hits 20/20; directed tests hit 6–12) | `[COV] functional coverage = 20 / 20 bins (100.0%)` |
| Assertions | **7 `assert property` + 2 `cover property`**, bound into the DUT | `rtl/apb_assertions.sv` |
| Mutation testing | **3 / 3 injected bugs caught** | `make mutants` |
| UVM testbench | **elaborates with 0 errors** (slang 12.2 / pyslang 12.2.0) | `python3 scripts/check_uvm_syntax.py` |
| Determinism | every run seeded; a failing seed reproduces exactly | `+verilator+seed+N` |
| Code size | 209 lines RTL · 404 lines lite TB · 538 lines UVM TB · 736 lines tooling | `wc -l` |
| Runtime | regression **46.9 s**, mutation run **2 m 11 s** (cold build included, 8 vCPU WSL2) | `time make regress`, `time make mutants` |

Coverage is measured by the testbench's own bin model (`class coverage` in
`tb/lite/lite_pkg.sv`, `covergroup cg` in `tb/uvm/timer_coverage.sv`), not by a
simulator's code-coverage report. The 20 bins are: 5 registers × read/write
(10), one "invalid address" read/write pair (2), four LOAD value classes (4),
PSLVERR seen, W1C-while-pending seen, interrupt seen, back-to-back transfer seen
(4).

---

## Architecture

The same architecture exists twice: `tb/lite` (plain SystemVerilog classes,
runs on Verilator) and `tb/uvm` (UVM agent, sequences, analysis ports). Stimulus,
checking and coverage mean the same thing in both.

```mermaid
flowchart LR
    subgraph TB["Testbench (SystemVerilog classes)"]
        T["Tests<br/>6 directed + random"]
        S["Sequences"]
        SQ["Sequencer<br/>uvm_sequencer #(apb_item)"]
        D["Driver<br/>SETUP → ACCESS"]
        IF["apb_if<br/>psel penable pwrite paddr pwdata<br/>prdata pready pslverr irq"]
        M["Monitor"]
        SB["Scoreboard<br/>reference model + compare"]
        COV["Functional coverage<br/>20 bins"]
    end
    DUT["timer_periph<br/>APB3 slave"]
    SVA["timer_assertions (bind)<br/>7 asserts, 2 covers"]

    T --> S --> SQ --> D --> IF
    IF -->|request| DUT
    DUT -->|response| IF
    IF --> M
    M --> SB
    M --> COV
    SVA -.->|observes| DUT
    TB -.->|lite: Verilator · UVM: Questa/VCS/Xcelium| DUT
```

### Components

| Item | Lite flow (`tb/lite`) | UVM flow (`tb/uvm`) | What it does |
|---|---|---|---|
| Transaction | `apb_txn` | `apb_item` (constrained-random) | One APB transfer: write, addr, wdata, rdata, slverr, idle cycles |
| Driver | `class driver` | `apb_driver` | Drives SETUP then ACCESS, samples the completing edge |
| Monitor | `class monitor` | `apb_monitor` | Emits one transaction per completed transfer (`psel & penable & pready`) |
| Scoreboard | `class scoreboard` | `timer_scoreboard` | Reference model of CTRL/LOAD/SCRATCH + pslverr prediction, compares every read |
| Coverage | `class coverage` (20 manual bins) | `timer_coverage` (covergroup, 2 crosses) | Address × direction, LOAD classes, W1C, interrupt, back-to-back |
| Sequences | test bodies in `class tests` | `timer_base_seq` + 5 sequences | Directed feature sequences and a constrained-random one |
| Tests | 6 tasks in `class tests` | 6 `uvm_test` classes | `smoke`, `reg_rw`/`reg_test`, `bad_addr`/`bad_addr_test`, `timer_irq`/`irq_test`, `load_corner`, `rand_stress`/`rand_test`, `full_test` |
| SVA | `rtl/apb_assertions.sv`, bound from `tb_top` | same file, bound from `uvm_tb_top` | Protocol timing, no-X outputs, irq definition, COUNT monotonicity |

The UVM flow also has `full_test` (every sequence back-to-back), which the lite
flow expresses as `+TEST=all`.

---

## DUT and register map

`rtl/timer_periph.sv` — a down-counting timer with a latched interrupt. One clock
domain, APB3, zero wait states, five 32-bit registers, `PSLVERR` on any address
that is not decoded.

| Offset | Name | Access | Reset | Description |
|---:|---|:---:|---:|---|
| 0x00 | `CTRL` | RW | 0 | `[0] EN` start/stop, `[1] IRQ_EN` unmask. Bits 31:2 reserved (read 0). |
| 0x04 | `STATUS` | mixed | 0 | `[0] RUNNING` (RO, mirrors EN), `[1] IRQ_PEND` (W1C, set by a timer event). |
| 0x08 | `LOAD` | RW | 0 | Reload value. Period = `LOAD + 1` cycles. |
| 0x0C | `COUNT` | RO | 0 | Current count. Writes are ignored (no error). |
| 0x10 | `SCRATCH` | RW | 0 | General-purpose register. |

Any other address — including unaligned ones — returns `PSLVERR = 1` during the
access phase, changes no state, and reads back 0.

### APB timing notes

- `PREADY` is tied high: every transfer completes in exactly two cycles (SETUP,
  then ACCESS). There is no wait-state support to verify yet — see the roadmap.
- `PSLVERR` is a combinational function of `PSEL & PENABLE & ~addr_ok`, so it is
  visible for the whole access phase (see panel 3 of the waveform figure).
- `irq = IRQ_PEND & IRQ_EN`. Disabling `IRQ_EN` masks the line but leaves
  `IRQ_PEND` latched.
- Enabling the timer (`CTRL.EN` 0→1) loads `COUNT <= LOAD` on that same edge.
- On the edge where `COUNT` reaches 0, `IRQ_PEND` is set and `COUNT` reloads — the
  period is `LOAD + 1` cycles. `LOAD = 0` therefore raises an interrupt event
  every cycle.
- If a write-1-to-clear to `STATUS.IRQ_PEND` lands on the same edge as a timer
  event, the timer event wins (the later non-blocking assignment in the RTL).
- The driver changes bus signals 1 ns after the clock edge and samples at the
  edge, so there is no clocking block in either flow.

---

## Verification plan

Traceability from feature to check to coverage. The same table is kept in
[`docs/regmap.md`](docs/regmap.md).

| # | Feature | Check (who fails if it breaks) | Coverage bin | Test |
|---|---|---|---|---|
| 1 | Reset values | `smoke` compares, `a_no_x_outputs` | `hit_reg_rd[0..4]` | `smoke` / `smoke_test` |
| 2 | R/W registers, reserved bits masked | scoreboard read compare, `reg_rw` walking ones/zeros | `hit_reg_wr/rd` × 5 + `cp_ctrl` | `reg_rw` / `reg_test` |
| 3 | `COUNT` is read-only | `reg_rw` writes `0xDEADBEEF`, expects 0 | `hit_reg_wr[3]` | `reg_rw` |
| 4 | `STATUS.RUNNING` is read-only | `reg_rw` write-then-read | `hit_reg_wr[1]` | `reg_rw` |
| 5 | Address decode / `PSLVERR` | scoreboard `pslverr !== !addr_valid`, `bad_addr`, `a_pslverr_only_in_access` | `hit_slverr` | `bad_addr` / `bad_addr_test` |
| 6 | W1C: writing 1 clears, writing 0 does not | `timer_irq` directed check; `BUG_W1C` mutant | `hit_w1c_pending` | `timer_irq` / `irq_test` |
| 7 | Interrupt period is `LOAD + 1` | `timer_irq` cycle-accurate measurement of three rising edges | `hit_load_cls` | `timer_irq` |
| 8 | `IRQ_EN` masks the line, `IRQ_PEND` stays latched | `timer_irq`, `a_irq_definition` | `hit_irq_seen` | `timer_irq` |
| 9 | `LOAD = 0` and `LOAD = 1` corners | `load_corner` | `hit_load_cls[0..1]` | `load_corner` |
| 10 | APB setup→access protocol | `a_setup_then_access`, `a_no_penable_without_psel`, `a_ctrl_stable` | `hit_back2back` | every test |
| 11 | `COUNT` decrements while enabled | `a_count_decrements` | — | every test |
| 12 | Random register/bus traffic | scoreboard on every transfer | all 20 bins | `rand_stress` / `rand_test` |

---

## Quick start

### Prerequisites

| Tool | Version used here | Notes |
|---|---|---|
| Verilator | **5.054** — the only version tested here | needs `--binary --timing --assert`; older 5.x releases were not tested |
| Python | 3.12 (3.9+ works) | standard library only for `regress.py`, `make_dashboard.py` |
| GNU make, g++ | any recent | to compile the Verilated model |
| matplotlib | 3.11 | only for `scripts/render_waves.py` (the waveform image) |
| pyslang | 12.2 | only for the UVM static check |
| A UVM simulator | Questa / VCS / Xcelium | only for the UVM flow; not needed for the Verilator flow |

### Install

```bash
# Ubuntu / Debian / WSL
sudo apt-get update && sudo apt-get install -y verilator make g++ python3
pip install matplotlib pyslang          # optional: waveforms + UVM static check

# macOS
brew install verilator make python3
pip3 install matplotlib pyslang
```

A root-free alternative (used to produce the numbers in this README on a machine
without sudo) is a conda-forge environment:

```bash
micromamba create -p ~/vlenv -c conda-forge verilator make gxx_linux-64
micromamba run -p ~/vlenv make regress
```

### Targets

| Command | What it does |
|---|---|
| `make lint` | `verilator --lint-only -Wall` on the RTL |
| `make run TEST=timer_irq SEED=3` | build and run one test with one seed |
| `make regress` | 6 tests × 5 seeds in parallel, summary to `regress_results/` |
| `make mutants` | inject 3 known RTL bugs, fail if any escapes |
| `make waves TEST=timer_irq` | same run, dumps `build/waves.vcd` |
| `make uvm SIM=questa UVM_TEST=rand_test` | run the UVM flow on a commercial simulator |
| `make clean` | remove `build/`, `regress_results/`, `*.vcd` |

### Expected output

```console
$ make regress
## Regression summary

| test | seeds | pass | fail |
|---|---|---|---|
| bad_addr | 5 | 5 | 0 |
| load_corner | 5 | 5 | 0 |
| rand_stress | 5 | 5 | 0 |
| reg_rw | 5 | 5 | 0 |
| smoke | 5 | 5 | 0 |
| timer_irq | 5 | 5 | 0 |

Best single-run functional coverage: 100% of bins

**Total: 30/30 passed**
```

![Terminal output of make regress: 30/30 passed, 100% of bins, 46.9 s wall time](docs/img/regress.png)

A single run looks like this (real output, `+TEST=timer_irq`):

```console
$ make waves TEST=timer_irq
[TB] running test 'timer_irq'
[COV] functional coverage = 8 / 20 bins (40.0%)
[TB] checks=10 errors=0
TEST PASSED : timer_irq
wrote build/waves.vcd  (gtkwave build/waves.vcd)
```

---

## UVM flow

`tb/uvm` is the same environment in UVM: `apb_agent` (sequencer, driver, monitor),
`apb_item` with five constraints, five sequences, six tests, a covergroup with
two crosses, and a scoreboard fed by an analysis port.

| Test | Sequence | Proves |
|---|---|---|
| `smoke_test` | `reset_seq` | reset values of all five registers |
| `reg_test` | `reg_walk_seq` | walking ones/zeros, RO fields, reserved-bit masking |
| `bad_addr_test` | `bad_addr_seq` | `PSLVERR` and no side effects on 64 bad addresses |
| `irq_test` | `irq_seq` | interrupt fires, W1C selectivity, mask behaviour |
| `rand_test` | `rand_seq` | constrained-random traffic, `+NUM_ITEMS` transfers |
| `full_test` | all sequences | everything back-to-back in one run |

```bash
# Questa
python3 scripts/run_uvm.py --sim questa --test irq_test --seed 7
make uvm SIM=questa UVM_TEST=rand_test SEED=3

# VCS
python3 scripts/run_uvm.py --sim vcs --all --seeds 5

# Xcelium
python3 scripts/run_uvm.py --sim xcelium --test full_test --seed 11

# Knobs
+UVM_TESTNAME=<test>      # which test to run
+NUM_ITEMS=<n>            # rand_test transfer count (default 2000)
-sv_seed / +ntb_random_seed / -svseed   # per-simulator seed
+define+BUG_NO_ERR | BUG_W1C | BUG_LOAD_MSB   # run a mutation through UVM
```

`run_uvm.py` writes one log per run to `regress_results/uvm_<test>_s<seed>.log`
and exits non-zero on `UVM_ERROR` / `UVM_FATAL`, an SVA failure, or a missing
`TEST PASSED` line.

> **What CI does and does not do.** CI does **not** simulate the UVM testbench —
> that needs a licensed simulator, which is not available in this environment and
> is not part of the GitHub Actions runner. Instead CI **elaborates** the UVM
> testbench with the open-source [slang](https://github.com/MikePopoloski/slang)
> compiler (`scripts/check_uvm_syntax.py`), which catches syntax, type and
> elaboration errors: the last check reported **0 errors** and resolved the top
> module `uvm_tb_top`. Nothing in this repository claims the UVM tests have been
> *run* on a commercial simulator.

---

## Regression, dashboard and CI

![Regression dashboard: 30/30 passed, 20 coverage bins, 3/3 mutants caught, pass/fail heatmap per test and seed](docs/img/dashboard.png)

**Live dashboard:** <https://hulamanisrinish-cpu.github.io/SoC-Verification-Lab-SystemVerilog-UVM-Peripheral-Verification-Regression-Framework/>
(rebuilt by CI on every push to `main` from the machine-readable results).

`scripts/regress.py` builds once, then runs one process per test × seed in
parallel. It writes:

| File | Contents |
|---|---|
| `regress_results/summary.json` | one record per run: test, seed, pass, first error lines, coverage bins, seconds |
| `regress_results/summary.md` | the table printed above, plus the first failure line per failing test |
| `regress_results/meta.json` | commit SHA, UTC timestamp, wall time, Verilator version, CPU count |
| `regress_results/mutants.json` | per-mutant: caught by which tests, per-test runs |
| `regress_results/*.log` | full simulator log per run |

`scripts/make_dashboard.py` turns those files into one self-contained
`docs/dashboard/index.html` (inline CSS, no external requests) with the
test × seed heatmap, coverage, the mutation table, runtime, timestamp and commit.

Failures are summarised, not hidden: the runner greps for `[SCB] MISMATCH`,
`[TEST] FAIL`, `[SVA]`, `%Error` and `Assertion failed`, records the first match
per run, and exits non-zero.

### Reproducing a failure

```bash
# 1. run the failing combination again, same seed
make run TEST=timer_irq SEED=3
# or, with the waves on
make waves TEST=timer_irq SEED=3
# 2. open the dump and add the interesting signals
gtkwave build/waves.vcd
# 3. if there is no local GTKWave, render the four key events with matplotlib
python3 scripts/render_waves.py build/waves.vcd docs/img/waveform.png
# 4. read the first error the checker raised
grep -m3 -E 'MISMATCH|FAIL|SVA' regress_results/clean_timer_irq_s3.log
```

### CI

`.github/workflows/ci.yml` runs on every push and PR, plus a weekly scheduled run:

| Job | Steps |
|---|---|
| `verilator-regression` | install Verilator → `make lint` → 6×5 regression → mutation check → build dashboard → step summary → upload logs + dashboard artifacts |
| `uvm-static-check` | install `pyslang` → `scripts/check_uvm_syntax.py` (UVM elaboration, 0 errors expected) |
| `deploy-pages` | on `main` only: publish `docs/dashboard` to GitHub Pages |

<details>
<summary>Full regression log (real output, cold build)</summary>

```console
$ time make regress
python3 scripts/regress.py --seeds 5
## Regression summary

| test | seeds | pass | fail |
|---|---|---|---|
| bad_addr | 5 | 5 | 0 |
| load_corner | 5 | 5 | 0 |
| rand_stress | 5 | 5 | 0 |
| reg_rw | 5 | 5 | 0 |
| smoke | 5 | 5 | 0 |
| timer_irq | 5 | 5 | 0 |

Best single-run functional coverage: 100% of bins

**Total: 30/30 passed**

real	0m46.890s
user	0m37.032s
sys	0m4.113s
regress rc=0
```

</details>

---

## Mutation testing

Three bugs are compiled into the RTL with `+define+`, and the same 6 tests are
re-run against each. A mutant that survives means the testbench cannot tell the
correct RTL from broken RTL.

| Mutant | Injected change | Caught by (measured) | What a miss would mean |
|---|---|---|---|
| `BUG_NO_ERR` | `pslverr` tied to 0 | `bad_addr`, `rand_stress` | The testbench would accept silently dropped transactions |
| `BUG_W1C` | writing `STATUS` clears `IRQ_PEND` unconditionally (ignores which bit was written) | `timer_irq` | Any write to STATUS would clear a pending interrupt |
| `BUG_LOAD_MSB` | `LOAD` keeps only 31 bits (`{1'b0, pwdata[30:0]}`) | `reg_rw`, `rand_stress` | A 32-bit reload value would be silently truncated |

```console
$ make mutants
BUG_NO_ERR     CAUGHT by bad_addr, rand_stress
BUG_W1C        CAUGHT by timer_irq
BUG_LOAD_MSB   CAUGHT by reg_rw, rand_stress
```

![Terminal output of make mutants: all three injected bugs caught, 2 m 11 s wall time](docs/img/mutants.png)

### The W1C hole

`BUG_W1C` replaces this:

```systemverilog
A_STATUS: if (pwdata[1]) irq_pend <= 1'b0;   // write 1 to clear, write 0 keeps it
```

with this:

```systemverilog
A_STATUS: irq_pend <= 1'b0;                  // any write clears it
```

Both implementations pass a test that only ever writes the clear bit — the two
behaviours are identical when `pwdata[1] == 1`. They only differ on a write where
bit 1 is 0, which is exactly the case the test has to produce:

```systemverilog
e.write(A_STATUS, 32'h1);               // bit 1 is 0: must NOT clear
e.read(A_STATUS, d); e.expect_eq("W1C ignores zero bit", d, 32'h3);
```

`timer_irq` writes `0x1` before writing `0x2`, which is why it is the only test
that catches this mutant. A "write 1 to clear" check that only ever writes a 1
is a check that cannot fail — this mutant exists to keep that honest. The same
reasoning applies to `BUG_LOAD_MSB`: `reg_rw` walks zeros as well as ones, so
bit 31 is exercised in both directions.

<details>
<summary>Full mutation log (real output)</summary>

```console
$ time make mutants
python3 scripts/regress.py --mutants
BUG_NO_ERR     CAUGHT by bad_addr, rand_stress
BUG_W1C        CAUGHT by timer_irq
BUG_LOAD_MSB   CAUGHT by reg_rw, rand_stress

real	2m10.919s
user	1m45.586s
sys	0m8.641s
mutants rc=0
```

</details>

---

## Waveform debug walkthrough

`make waves TEST=all SEED=1` dumps every signal in the testbench hierarchy to
`build/waves.vcd`. The figure below is rendered from that dump by
`scripts/render_waves.py`; each panel is a real window of the real simulation.

![Four annotated waveform panels: APB write to LOAD, APB read of STATUS, PSLVERR on an invalid address, and the interrupt event where COUNT reaches zero](docs/img/waveform.png)

1. **APB write, `LOAD <- 0x0000000a`** (access at ~5495 ns). `PSEL` rises with
   `PWRITE=1`, `PENABLE` follows one cycle later, `PREADY` is high in both, and
   `PADDR=0x08` is stable across the two phases — the assertion
   `a_ctrl_stable` is checking exactly that window.
2. **APB read, `STATUS`** (access at ~5675 ns). Same two-phase shape with
   `PWRITE=0`; the slave drives `PRDATA=0x00000003` (RUNNING | IRQ_PEND) only
   while `PSEL` is high, which is why the read mux is gated on `psel & ~pwrite`.
3. **Invalid address** (`0x14`, access at ~2895 ns). `PSLVERR` is asserted for
   the whole access phase while `PRDATA` stays 0 — no state change, and the
   scoreboard independently predicts `pslverr == !addr_valid`.
4. **Interrupt** (`EN` rises at ~5525 ns, `irq` at ~5635 ns). `COUNT` walks
   10→0, `IRQ_PEND` latches on the edge `COUNT` is 0, and `irq` follows one
   cycle later because it is `IRQ_PEND & IRQ_EN`. That 11-cycle spacing is what
   `timer_irq` measures across three consecutive rising edges.

To explore by hand, add signals in GTKWave with:

```tcl
gtkwave build/waves.vcd
# bus: tb_top.bus.{psel,penable,pwrite,paddr,pwdata,prdata,pready,pslverr,irq}
# dut: tb_top.dut.{en,irq_en,irq_pend,load,count,scratch}
```

---

## Project structure

```text
soc-verification-lab/
├── rtl/
│   ├── timer_periph.sv          # DUT: APB3 timer with W1C interrupt (120 lines)
│   ├── apb_if.sv                # APB3 interface + registered cap_* sample
│   └── apb_assertions.sv        # 7 asserts + 2 covers, bound into the DUT
├── tb/
│   ├── lite/                    # Verilator flow (no UVM)
│   │   ├── lite_pkg.sv          # txn, driver, monitor, scoreboard, coverage, tests
│   │   └── tb_top.sv            # clock/reset, DUT, bind, waveform dump, timeout
│   └── uvm/                     # UVM flow
│       ├── apb_item.sv          # constrained-random transaction
│       ├── apb_agent.sv         # sequencer + driver + monitor + agent
│       ├── timer_seqs.sv        # base + 5 sequences
│       ├── timer_scoreboard.sv  # reference model, masks COUNT/IRQ_PEND
│       ├── timer_coverage.sv    # covergroup with two crosses
│       ├── timer_env.sv         # agent + scoreboard + coverage wiring
│       ├── timer_tests.sv       # 6 uvm_test classes
│       ├── timer_pkg.sv         # package
│       └── uvm_tb_top.sv        # top: DUT, bind, config_db, run_test
├── scripts/
│   ├── regress.py               # test × seed runner, mutants, JSON/MD summaries
│   ├── make_dashboard.py        # regress_results -> docs/dashboard/index.html
│   ├── render_waves.py          # VCD -> annotated waveform figure (matplotlib)
│   ├── run_uvm.py               # UVM on questa / vcs / xcelium
│   └── check_uvm_syntax.py      # UVM elaboration with slang (CI)
├── docs/
│   ├── regmap.md                # register map + verification plan
│   ├── img/                     # architecture, waveform, dashboard, terminal shots
│   ├── logs/                    # captured regression + mutation output
│   └── dashboard/index.html     # generated dashboard (published to Pages)
├── .github/
│   ├── workflows/ci.yml         # lint, regression, mutants, UVM check, Pages
│   ├── ISSUE_TEMPLATE/          # bug report, feature request
│   └── PULL_REQUEST_TEMPLATE.md
├── Makefile                     # lint / run / waves / regress / mutants / uvm
├── CITATION.cff · CHANGELOG.md · CONTRIBUTING.md · SECURITY.md
└── LICENSE                      # MIT
```

---

## Design decisions and known limitations

**Two testbenches, one architecture.** Verilator cannot run UVM (no constrained
randomisation engine, no `uvm_pkg`), so the CI-runnable flow is written as plain
classes that mirror the UVM components one-for-one. The cost is duplication; the
benefit is that the checker, coverage and stimulus ideas are provably the same in
both flows, and every directed test exists in both.

**Registered `cap_*` signals in `apb_if`.** A class-based testbench on Verilator
can hang when it samples a combinational DUT output through a virtual interface
in the same time step the DUT drives it. `apb_if` therefore keeps an edge-sampled
copy (`cap_valid`, `cap_write`, `cap_addr`, `cap_wdata`, `cap_rdata`,
`cap_slverr`, `irq_q`) and the lite monitor reads only those. UVM simulators
ignore them and sample the raw signals, which is what a real APB monitor does.

**Driver timing.** The lite driver changes the bus 1 ns after the clock edge and
samples at the edge; the UVM driver uses non-blocking assignments from a
`@(posedge pclk)` context. Both are race-free with the DUT without needing a
clocking block, which Verilator's `--timing` handles more predictably.

**`COUNT` and `STATUS.IRQ_PEND` are not compared by the scoreboard.** They are
time-dependent: `COUNT` depends on when the access lands relative to a reload,
and `IRQ_PEND` can be set or cleared on the same edge. The scoreboard masks
`IRQ_PEND` (`0xFFFF_FFFD`) and skips `COUNT`; the timing behaviour is instead
pinned by `a_count_decrements`, `a_irq_definition` and the cycle-accurate period
measurement in `timer_irq`/`irq_seq`. This is a deliberate split of
responsibility, not a gap: a checker that modelled the counter would have to
re-implement the RTL's timing.

**Zero wait states only.** `PREADY` is tied high, so no wait-state path exists to
test. The driver already loops on `PREADY` in the UVM flow, so adding wait states
is a DUT change plus one sequence knob (see roadmap).

**Randomisation.** The lite flow uses `$urandom_range` with hand-written
distributions instead of `rand`/`constrain`, because Verilator's constraint
solver support is limited. The UVM flow uses real constraints
(`dist` for address, data and idle cycles), so the two flows randomise the same
way in spirit but not in implementation.

**Mutation testing is `ifdef`-based.** The bugs live in the RTL behind
`ifdef BUG_*` guards so one file serves both the clean and mutated builds. A
production RTL would not ship those guards; here they make the mutation point
explicit and reviewable.

**Dashboard numbers come from files, not estimates.** `make_dashboard.py` reads
`summary.json`, `mutants.json` and `meta.json`; if a file is missing the section
says so rather than showing a plausible-looking zero.

---

## Roadmap

- [ ] **APB `PREADY` wait states** — stretch the access phase, hold `PENABLE`,
      add `a_access_until_ready` and a `BUG_PREADY_STUCK0` mutant.
- [ ] **APB4 strobes** — `PPROT`, `PSTRB` and a byte-write register to verify
      partial writes (needs a second register with byte enables).
- [ ] **UVM RAL + predictor** — replace the hand-written reference model with a
      `uvm_reg_block` and an explicit predictor; keep the current scoreboard as a
      second, independent check.
- [ ] **A second peripheral** — a small SPI or UART block on the same bus, to
      exercise a multi-agent environment and cross-peripheral coverage.
- [ ] **Code-coverage merge** — combine simulator line/toggle/FSM coverage across
      the 30 seed runs and publish it next to the functional coverage.
- [ ] **Formal with SymbiYosys** — prove the APB protocol assertions and the
      counter's period bound for all sequences, not just the simulated ones.

---

## Contributing

Contributions are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md) for the
three-command loop (`make lint`, `make regress`, `make mutants`) and what belongs
in `rtl/` versus `tb/`. Please follow the
[Code of Conduct](CODE_OF_CONDUCT.md) and report security issues as described in
[SECURITY.md](SECURITY.md) rather than in a public issue.

## License

Released under the [MIT License](LICENSE). Copyright (c) 2026 **Srinish**.

## Citation

If you use this environment or its regression/mutation flow in your own work:

```bibtex
@software{hulamani_soc_verification_lab_2026,
  author  = {Hulamani, Srinish},
  title   = {SoC Verification Lab: SystemVerilog + UVM Peripheral Verification
             and Regression Framework},
  year    = {2026},
  version = {1.0.0},
  license = {MIT},
  url     = {https://github.com/hulamanisrinish-cpu/SoC-Verification-Lab-SystemVerilog-UVM-Peripheral-Verification-Regression-Framework}
}
```

See also [CITATION.cff](CITATION.cff).

## Author

**Srinish** — B.E. Electronics and Communication Engineering,
KLE Institute of Technology.
LinkedIn: [linkedin.com/in/cipherbysrinish](https://linkedin.com/in/cipherbysrinish)

## Acknowledgements

- [Verilator](https://www.veripool.org/verilator/) — the open-source simulator
  that makes a licence-free CI regression possible.
- [Accellera UVM](https://www.accellera.org/downloads/standards/uvm) and
  [uvm-core](https://github.com/accellera-official/uvm-core) — the UVM sources
  used by the elaboration check.
- [slang](https://github.com/MikePopoloski/slang) — SystemVerilog front end used
  for the UVM static check.
- [GTKWave](https://gtkwave.sourceforge.net/) — the viewer `make waves` targets.
- [Contributor Covenant](https://www.contributor-covenant.org/) — code of conduct
  text.

---

<sub>Measured on: WSL2 Ubuntu, 8 vCPU, Verilator 5.054 (conda-forge), Python
3.12, slang 12.2.0, on 2026-12-04. The UVM flow was statically elaborated, not
simulated — see the note in [UVM flow](#uvm-flow).</sub>
