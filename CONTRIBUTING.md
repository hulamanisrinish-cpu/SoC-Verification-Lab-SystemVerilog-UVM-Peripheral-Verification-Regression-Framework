# Contributing

Thanks for looking at this project. It is a small, self-contained verification
environment, so the loop is short: change something, run three commands, open a PR.

## Quick loop

```bash
make lint        # Verilator -Wall on the RTL
make regress     # 6 tests x 5 seeds, writes regress_results/summary.{json,md}
make mutants     # 3 injected bugs; every one must be caught
```

All three must pass before a PR is reviewable. The UVM testbench is checked
separately (it needs a commercial simulator to *run*):

```bash
pip install pyslang
python3 scripts/check_uvm_syntax.py
```

## What belongs where

| Path | Contents |
|---|---|
| `rtl/` | Synthesizable RTL, the interface, and the bound assertions. No testbench code. |
| `tb/lite/` | The Verilator-runnable class testbench (driver, monitor, scoreboard, coverage, tests). |
| `tb/uvm/` | The same architecture in UVM: agent, sequences, tests, covergroup. |
| `scripts/` | Regression runner, UVM runners, dashboard generator, waveform renderer. |
| `docs/` | Register map, images, generated dashboard, captured logs. |

Keep the two testbenches behaviourally equivalent. If you add a directed test
to `tb/lite/lite_pkg.sv`, add the matching sequence and test to `tb/uvm/`.

## Adding a test

1. Add the task to `class tests` in `tb/lite/lite_pkg.sv` and register it in `run(string name)`.
2. Add the name to `TESTS` in `scripts/regress.py` so the regression picks it up.
3. Add a `sequencer`-based sequence + test class in `tb/uvm/` if the feature is new.
4. State what it proves in the verification plan table in `docs/regmap.md`.

## Adding a mutation

`MUTANTS` in `scripts/regress.py` lists the `+define+` names; the RTL guards the
bug with `ifdef`. A new mutant is only useful if a test fails on it — run
`make mutants` and confirm it is reported as `CAUGHT by ...`. A mutant that
escapes is a real hole in the testbench, not a broken mutation.

## Style

- RTL: ANSI-style ports, `logic`, `always_comb` / `always_ff`, one module per file.
- Testbench: classes in a package, no virtual-interface reads of combinational
  DUT outputs (see the Verilator note in the README).
- Scripts: Python 3.9+, standard library only for `regress.py` and
  `make_dashboard.py` (`render_waves.py` needs matplotlib).

## Commits

Conventional commits (`feat:`, `fix:`, `docs:`, `ci:`, `test:`, `chore:`), one
logical change per commit. Mention the affected area, for example:

```text
fix(rtl): keep IRQ_PEND latched when a W1C lands on a timer event
```

## Reporting bugs

Use the issue templates. For a failing random seed, include the test name, the
seed, and the first `[SCB] MISMATCH` / `[SVA]` line from
`regress_results/clean_<test>_s<seed>.log`.

## Code of conduct

Participation is covered by [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
