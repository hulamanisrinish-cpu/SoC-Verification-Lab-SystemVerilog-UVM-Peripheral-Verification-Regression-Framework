#!/usr/bin/env python3
"""Regression runner for the Verilator ("lite") flow.

  python3 scripts/regress.py --seeds 5          # tests x seeds, summary table
  python3 scripts/regress.py --mutants          # inject bugs; each must FAIL
  python3 scripts/regress.py --tests smoke reg_rw --seeds 3 --jobs 4

Exit code is non-zero if any run fails (or, with --mutants, if any bug escapes).
Per-run logs go to regress_results/<name>.log and a machine-readable
regress_results/summary.json / summary.md is written for CI artifacts.
"""
import argparse, concurrent.futures as cf, datetime, json, os, re, subprocess, sys, time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "regress_results"
RTL = ["rtl/apb_if.sv", "rtl/timer_periph.sv", "rtl/apb_assertions.sv"]
TB = ["tb/lite/lite_pkg.sv", "tb/lite/tb_top.sv"]
TESTS = ["smoke", "reg_rw", "bad_addr", "timer_irq", "load_corner", "rand_stress"]
MUTANTS = ["BUG_NO_ERR", "BUG_W1C", "BUG_LOAD_MSB"]


def git_sha() -> str:
    try:
        r = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True)
        return r.stdout.strip() or "unknown"
    except OSError:
        return "unknown"


def tool_version() -> str:
    try:
        r = subprocess.run(["verilator", "--version"], capture_output=True, text=True)
        return (r.stdout.strip().splitlines() or ["unknown"])[0]
    except OSError:
        return "unknown"


def meta(mode: str, wall: float) -> dict:
    return dict(mode=mode, commit=git_sha(),
                timestamp=datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
                wall_seconds=round(wall, 1), verilator=tool_version(),
                cpu_count=os.cpu_count(), platform=sys.platform)


def build(tag: str, defines=()) -> Path:
    mdir = ROOT / "build" / tag
    mdir.mkdir(parents=True, exist_ok=True)
    cmd = ["verilator", "--binary", "--timing", "--assert", "-Wno-fatal", "-Wno-WIDTH",
           "-Wno-UNUSEDSIGNAL", "-Wno-DECLFILENAME", "-Wno-INITIALDLY",
           "--top-module", "tb_top", "-Mdir", str(mdir)]
    cmd += [f"-D{d}" for d in defines] + RTL + TB
    r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stdout, r.stderr)
        sys.exit(f"build failed ({tag})")
    return mdir / "Vtb_top"


FAIL_PAT = re.compile(r"^(\[SCB\] MISMATCH.*|\[TEST\] FAIL.*|.*\[SVA\].*|%Error.*|.*Assertion failed.*)$")


def run_one(exe: Path, test: str, seed: int, tag: str):
    t0 = time.time()
    try:
        p = subprocess.run([str(exe), f"+TEST={test}", f"+verilator+seed+{seed}",
                            "+verilator+rand+reset+2"],
                           cwd=ROOT, capture_output=True, text=True, timeout=300)
        log, rc = p.stdout + p.stderr, p.returncode
    except subprocess.TimeoutExpired:
        log, rc = "TEST FAILED : timeout (wall clock)", 1
    OUT.mkdir(exist_ok=True)
    (OUT / f"{tag}_{test}_s{seed}.log").write_text(log)
    passed = "TEST PASSED" in log and "TEST FAILED" not in log and rc == 0
    errors = [l.strip() for l in log.splitlines() if FAIL_PAT.match(l.strip())]
    cov = re.search(r"functional coverage = (\d+) / (\d+)", log)
    return dict(test=test, seed=seed, passed=passed, errors=errors,
                cov=(int(cov.group(1)), int(cov.group(2))) if cov else None,
                secs=round(time.time() - t0, 2))


def summarize(results, title):
    lines = [f"## {title}", "", "| test | seeds | pass | fail |", "|---|---|---|---|"]
    for t in sorted({r['test'] for r in results}):
        rs = [r for r in results if r['test'] == t]
        ok = sum(r['passed'] for r in rs)
        lines.append(f"| {t} | {len(rs)} | {ok} | {len(rs) - ok} |")
    bad = [r for r in results if not r['passed']]
    if bad:
        lines += ["", "### Failures (first lines)", ""]
        for r in bad:
            lines.append(f"* `{r['test']}` seed {r['seed']}: " +
                         (r['errors'][0] if r['errors'] else "no message (timeout/crash)"))
    covs = [r['cov'] for r in results if r['cov']]
    if covs:
        lines += ["", f"Best single-run functional coverage: "
                      f"{max(100*a/b for a, b in covs):.0f}% of bins"]
    lines.append(f"\n**Total: {len(results) - len(bad)}/{len(results)} passed**")
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tests", nargs="*", default=TESTS)
    ap.add_argument("--seeds", type=int, default=3)
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 2)
    ap.add_argument("--mutants", action="store_true")
    a = ap.parse_args()

    t_start = time.time()
    OUT.mkdir(exist_ok=True)

    if a.mutants:
        escaped, record = [], []
        for m in MUTANTS:
            exe = build(m.lower(), [m])
            res = [run_one(exe, t, 1, m.lower()) for t in TESTS]
            caught = [r['test'] for r in res if not r['passed']]
            status = "CAUGHT by " + ", ".join(caught) if caught else "ESCAPED"
            print(f"{m:14s} {status}")
            record.append(dict(name=m, caught_by=caught, escaped=not caught, runs=res))
            if not caught:
                escaped.append(m)
        (OUT / "mutants.json").write_text(json.dumps(
            dict(mutants=record, meta=meta("mutants", time.time() - t_start)), indent=2))
        sys.exit(f"mutants escaped: {escaped}" if escaped else 0)

    exe = build("clean")
    jobs = [(t, s) for t in a.tests for s in range(1, a.seeds + 1)]
    with cf.ThreadPoolExecutor(a.jobs) as ex:
        results = list(ex.map(lambda j: run_one(exe, j[0], j[1], "clean"), jobs))
    md = summarize(results, "Regression summary")
    (OUT / "summary.md").write_text(md + "\n")
    (OUT / "summary.json").write_text(json.dumps(results, indent=2))
    (OUT / "meta.json").write_text(json.dumps(
        meta("regress", time.time() - t_start), indent=2))
    print(md)
    sys.exit(0 if all(r['passed'] for r in results) else 1)


if __name__ == "__main__":
    main()
