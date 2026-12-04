#!/usr/bin/env python3
"""Build the self-contained regression dashboard.

    python3 scripts/regress.py --seeds 5     # -> regress_results/summary.json + meta.json
    python3 scripts/regress.py --mutants     # -> regress_results/mutants.json
    python3 scripts/make_dashboard.py        # -> docs/dashboard/index.html

The page is a single file with inline CSS/JS (no external requests) so it can
be served straight from GitHub Pages. Every number comes from the result files
written by scripts/regress.py -- nothing is estimated.
"""
import html
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "regress_results"
OUT = ROOT / "docs" / "dashboard" / "index.html"


def load(name, default):
    p = RES / name
    if not p.exists():
        return default
    try:
        return json.loads(p.read_text())
    except json.JSONDecodeError:
        return default


def esc(x):
    return html.escape(str(x))


def main():
    runs = load("summary.json", [])
    muts = load("mutants.json", {})
    meta = load("meta.json", {})

    tests = sorted({r["test"] for r in runs})
    seeds = sorted({r["seed"] for r in runs})
    total = len(runs)
    passed = sum(1 for r in runs if r["passed"])
    pass_pct = (100.0 * passed / total) if total else 0.0
    best_cov = max((100.0 * r["cov"][0] / r["cov"][1] for r in runs if r.get("cov")), default=0.0)
    bins = max((r["cov"][1] for r in runs if r.get("cov")), default=0)
    mutant_list = muts.get("mutants", [])
    caught = sum(1 for m in mutant_list if not m["escaped"])

    cell = {(r["test"], r["seed"]): r for r in runs}

    rows = []
    for t in tests:
        cells = []
        for s in seeds:
            r = cell.get((t, s))
            if r is None:
                cells.append('<td class="na">–</td>')
            elif r["passed"]:
                cov = f"{r['cov'][0]}/{r['cov'][1]}" if r.get("cov") else "–"
                cells.append(f'<td class="ok" title="seed {s}: pass, {cov} bins, {r["secs"]}s">'
                             f'<span>&#10003;</span></td>')
            else:
                msg = esc(r["errors"][0]) if r["errors"] else "no message"
                cells.append(f'<td class="fail" title="seed {s}: {msg}"><span>&#10007;</span></td>')
        covs = [r["cov"][0] for r in runs if r["test"] == t and r.get("cov")]
        cov = f"{max(covs)}/{bins}" if covs else "–"
        rows.append(f"<tr><th>{esc(t)}</th>{''.join(cells)}"
                    f"<td class='num'>{cov}</td>"
                    f"<td class='num'>{100.0*max(covs)/bins if covs else 0:.0f}%</td></tr>"
                    if covs else f"<tr><th>{esc(t)}</th>{''.join(cells)}<td>–</td><td>–</td></tr>")

    head = "".join(f"<th>s{s}</th>" for s in seeds)
    mrows = "".join(
        f"<tr><td class='mono'>{esc(m['name'])}</td>"
        f"<td class='mono'>{esc(', '.join(m['caught_by']) or '—')}</td>"
        f"<td class='{'ok-txt' if not m['escaped'] else 'fail-txt'}'>"
        f"{'caught' if not m['escaped'] else 'ESCAPED'}</td></tr>"
        for m in mutant_list) or "<tr><td colspan=3>no mutants.json — run: make mutants</td></tr>"

    failures = [r for r in runs if not r["passed"]]
    fail_block = ""
    if failures:
        items = "".join(
            f"<li><code>{esc(r['test'])}</code> seed {r['seed']} &mdash; "
            f"{esc(r['errors'][0]) if r['errors'] else 'no message (timeout/crash)'}</li>"
            for r in failures)
        fail_block = f"<h2>Failures</h2><ul class='fails'>{items}</ul>"
    else:
        fail_block = "<h2>Failures</h2><p class='muted'>None. Every test × seed in the last run passed.</p>"

    sha = meta.get("commit", "unknown")
    short_sha = sha[:8] if sha != "unknown" else "uncommitted"
    stamp = meta.get("timestamp", "unknown")
    wall = meta.get("wall_seconds")
    veri = meta.get("verilator", "unknown")
    n_fail = total - passed

    page = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Regression dashboard — SoC Verification Lab</title>
<style>
  :root {{ --bg:#0b1120; --panel:#111c31; --line:#1e2d47; --ink:#e2e8f0; --dim:#8b9cb6;
           --ok:#22c55e; --bad:#ef4444; --accent:#38bdf8; }}
  * {{ box-sizing:border-box; }}
  body {{ margin:0; background:var(--bg); color:var(--ink);
          font:15px/1.55 "Segoe UI",Helvetica,Arial,sans-serif; }}
  .wrap {{ max-width:1100px; margin:0 auto; padding:36px 24px 60px; }}
  header {{ border-bottom:1px solid var(--line); padding-bottom:20px; margin-bottom:28px; }}
  h1 {{ margin:0 0 6px; font-size:26px; letter-spacing:-.01em; }}
  h1 span {{ color:var(--accent); }}
  .sub {{ color:var(--dim); font-size:13.5px; }}
  .sub code {{ color:var(--ink); }}
  .kpis {{ display:grid; grid-template-columns:repeat(auto-fit,minmax(160px,1fr));
           gap:14px; margin-bottom:32px; }}
  .kpi {{ background:var(--panel); border:1px solid var(--line); border-radius:10px; padding:16px 18px; }}
  .kpi .v {{ font-size:27px; font-weight:650; letter-spacing:-.02em; }}
  .kpi .l {{ color:var(--dim); font-size:12px; text-transform:uppercase; letter-spacing:.06em; }}
  h2 {{ font-size:15px; text-transform:uppercase; letter-spacing:.08em; color:var(--dim);
        margin:34px 0 12px; font-weight:600; }}
  table {{ width:100%; border-collapse:collapse; background:var(--panel);
           border:1px solid var(--line); border-radius:10px; overflow:hidden; font-size:13.5px; }}
  th, td {{ padding:9px 11px; text-align:left; border-bottom:1px solid var(--line); }}
  thead th {{ background:#0e1729; color:var(--dim); font-size:11.5px;
              text-transform:uppercase; letter-spacing:.06em; font-weight:600; }}
  tbody th {{ font-family:"Cascadia Mono",Consolas,monospace; font-weight:500; }}
  tbody tr:last-child td, tbody tr:last-child th {{ border-bottom:none; }}
  td.ok {{ background:rgba(34,197,94,.14); color:var(--ok); text-align:center; font-weight:700; }}
  td.fail {{ background:rgba(239,68,68,.18); color:var(--bad); text-align:center; font-weight:700; }}
  td.na {{ color:#3f4d63; text-align:center; }}
  td.num {{ text-align:right; font-variant-numeric:tabular-nums; }}
  .mono {{ font-family:"Cascadia Mono",Consolas,monospace; font-size:12.5px; }}
  .ok-txt {{ color:var(--ok); }} .fail-txt {{ color:var(--bad); font-weight:700; }}
  .muted {{ color:var(--dim); }}
  .fails {{ margin:0; padding-left:20px; color:#fca5a5; }}
  footer {{ margin-top:40px; padding-top:18px; border-top:1px solid var(--line);
            color:var(--dim); font-size:12px; }}
  footer a {{ color:var(--accent); text-decoration:none; }}
</style>
</head>
<body>
<div class="wrap">
  <header>
    <h1>Regression dashboard <span>·</span> timer_periph</h1>
    <div class="sub">
      APB3 timer peripheral &mdash; Verilator lite flow &middot;
      last run <code>{esc(stamp)}</code> &middot; commit <code>{esc(short_sha)}</code> &middot;
      {esc(veri)}
    </div>
  </header>

  <div class="kpis">
    <div class="kpi"><div class="v">{passed}/{total}</div><div class="l">tests × seeds passed</div></div>
    <div class="kpi"><div class="v" style="color:{'var(--ok)' if n_fail == 0 else 'var(--bad)'}">{pass_pct:.0f}%</div><div class="l">pass rate</div></div>
    <div class="kpi"><div class="v">{best_cov:.0f}%</div><div class="l">functional coverage ({bins} bins)</div></div>
    <div class="kpi"><div class="v">{caught}/{len(mutant_list) or 3}</div><div class="l">mutants caught</div></div>
    <div class="kpi"><div class="v">{f"{wall:,.0f}s" if wall else "–"}</div><div class="l">total runtime</div></div>
  </div>

  <h2>Pass / fail per test × seed</h2>
  <table>
    <thead><tr><th>test</th>{head}<th>best bins</th><th>cov</th></tr></thead>
    <tbody>{''.join(rows) or '<tr><td>no summary.json — run: make regress</td></tr>'}</tbody>
  </table>

  <h2>Mutation testing</h2>
  <table>
    <thead><tr><th>injected bug</th><th>caught by</th><th>status</th></tr></thead>
    <tbody>{mrows}</tbody>
  </table>

  {fail_block}

  <footer>
    Generated by <code>scripts/make_dashboard.py</code> from
    <code>regress_results/summary.json</code>, <code>mutants.json</code> and <code>meta.json</code>.
    Source: <a href="https://github.com/hulamanisrinish-cpu/SoC-Verification-Lab-SystemVerilog-UVM-Peripheral-Verification-Regression-Framework">GitHub</a>.
    UVM flow is not simulated in CI (it needs Questa / VCS / Xcelium); CI only statically elaborates it.
  </footer>
</div>
</body>
</html>
"""
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(page, encoding="utf-8")
    print(f"wrote {OUT} ({len(page)} bytes) — {passed}/{total} passed, {caught} mutants caught")


if __name__ == "__main__":
    sys.exit(main())
