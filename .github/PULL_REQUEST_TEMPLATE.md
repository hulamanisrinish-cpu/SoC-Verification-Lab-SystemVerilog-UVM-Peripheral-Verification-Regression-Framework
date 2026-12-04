## What and why

<!-- One or two sentences. Link the issue if there is one. -->

## Checklist

- [ ] `make lint` passes
- [ ] `make regress` passes (6 tests × 5 seeds)
- [ ] `make mutants` still reports 3/3 caught (or the new mutant count)
- [ ] `python3 scripts/check_uvm_syntax.py` reports 0 errors (if `tb/uvm` changed)
- [ ] RTL and testbench behaviour are unchanged unless this PR is a bug fix — if
      it is, the commit message explains the bug
- [ ] `docs/regmap.md` verification plan updated if a feature or check was added
- [ ] `CHANGELOG.md` updated under `Unreleased` for user-visible changes

## Evidence

<!-- Paste the summary table or the relevant log lines. Real output only. -->

```
```

## Waveforms / screenshots

<!-- For timing or dashboard changes, attach the image. -->
