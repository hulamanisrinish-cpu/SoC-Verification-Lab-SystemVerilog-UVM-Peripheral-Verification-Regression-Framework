# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and
the project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-04

First portfolio release of the verification environment.

### Added

- **DUT** — `rtl/timer_periph.sv`: APB3 slave, down-counting timer with a
  latched, write-1-to-clear interrupt. Five registers (CTRL, STATUS, LOAD,
  COUNT, SCRATCH), zero wait states, `PSLVERR` on any undecoded address.
- **Interface** — `rtl/apb_if.sv` with an edge-sampled `cap_*` shadow of the bus
  so class-based testbenches can read race-free values on Verilator.
- **Assertions** — `rtl/apb_assertions.sv`: 7 protocol/behavioural `assert
  property` checks and 2 `cover property` directives, bound into the DUT.
- **Verilator lite flow** — `tb/lite/`: transaction, driver, monitor, reference
  model with self-checking compares, 20-bin functional coverage model, and six
  tests (`smoke`, `reg_rw`, `bad_addr`, `timer_irq`, `load_corner`,
  `rand_stress`).
- **UVM flow** — `tb/uvm/`: agent (driver/monitor/sequencer), constrained-random
  `apb_item`, five sequences, six tests, a covergroup with two crosses, and an
  analysis-port scoreboard.
- **Regression** — `scripts/regress.py`: parallel test × seed runner, per-run
  logs, `summary.json` / `summary.md` / `meta.json`, non-zero exit on failure.
- **Mutation testing** — three injected RTL bugs (`BUG_NO_ERR`, `BUG_W1C`,
  `BUG_LOAD_MSB`) with a harness that fails the build if any mutant escapes.
- **Dashboard** — `scripts/make_dashboard.py` generates a self-contained
  `docs/dashboard/index.html` (test × seed heatmap, coverage, mutation table,
  runtime, commit) and CI publishes it to GitHub Pages.
- **Waveform tooling** — `make waves` dumps `build/waves.vcd`;
  `scripts/render_waves.py` renders an annotated four-panel figure from the real
  dump without needing GTKWave.
- **CI** — GitHub Actions: RTL lint, 30-run regression, mutation check, UVM
  static elaboration with slang, dashboard build and Pages deployment.

### Notes on correctness

Two behaviours are easy to get subtly wrong, so each has a mutant dedicated to
it and a check that fails when it breaks:

- `STATUS.IRQ_PEND` is write-1-to-clear on bit 1 only. `BUG_W1C` makes any write
  to `STATUS` clear the flag; that is only observable on a write where bit 1 is
  0, which is why `timer_irq` / `irq_seq` write `0x1` and assert the flag stays
  set. A timer event on the same edge wins over the W1C by assignment order.
- `LOAD` keeps all 32 bits. `BUG_LOAD_MSB` drops bit 31; it is caught by the
  walking-zeros half of `reg_rw`, which writes `~(1 << i)` and reads it back.

[1.0.0]: https://github.com/hulamanisrinish-cpu/SoC-Verification-Lab-SystemVerilog-UVM-Peripheral-Verification-Regression-Framework/releases/tag/v1.0.0
