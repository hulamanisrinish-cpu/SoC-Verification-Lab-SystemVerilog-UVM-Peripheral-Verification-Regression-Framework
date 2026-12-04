#!/usr/bin/env python3
"""Render an annotated waveform figure from the Verilator VCD dump.

    make waves TEST=all          # build/waves.vcd
    python3 scripts/render_waves.py build/waves.vcd docs/img/waveform.png

Finds four real events in the dump (an APB write, an APB read, a PSLVERR
access and the first rising edge of irq) and draws them as digital timing
diagrams with matplotlib -- no GTKWave needed in CI.

Requires: pip install matplotlib
"""
import re
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle

# ----------------------------------------------------------------- VCD parse
ID_RE = re.compile(r"^\s*\$var\s+\w+\s+\d+\s+(\S+)\s+(\S+)")


def parse_vcd(path):
    """Return (names, changes, scale_ps).

    names   : {'tb_top.bus.psel': '0', ...}
    changes : {'0': [(time_ps, '1'), ...], ...}
    """
    names, scope = {}, []
    changes = {}
    scale = 1
    t = 0
    with open(path) as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            if line.startswith("$scope"):
                scope.append(line.split()[2])
            elif line.startswith("$upscope"):
                scope.pop()
            elif line.startswith("$timescale"):
                unit = line.split()[1]
                scale = {"1ps": 1, "10ps": 10, "100ps": 100, "1ns": 1000}[unit]
            elif line.startswith("$var"):
                m = ID_RE.match(line)
                if m:
                    names[".".join(scope + [m.group(2)])] = m.group(1)
            elif line.startswith("#"):
                t = int(line[1:]) * scale
            elif line[0] in "01xXzZ" and len(line) > 1:
                changes.setdefault(line[1:], []).append((t, line[0]))
            elif line[0] == "b":
                val, ident = line[1:].split()
                changes.setdefault(ident, []).append((t, val))
    return names, changes, scale


def sample_at_edges(names, changes, sig_ids, dur_ps):
    """Sample sig_ids on every rising pclk edge -> list of (time, {sig: val})."""
    pclk = sig_ids["pclk"]
    events = []
    for sid, ch in changes.items():
        for t, v in ch:
            events.append((t, sid, v))
    events.sort(key=lambda e: e[0])
    cur, prev_clk, out, last_t = {}, None, [], 0
    for t, sid, v in events:
        cur[sid] = v
        if sid == pclk and v == "1" and prev_clk == "0":
            out.append((t, {s: cur.get(i, "0") for s, i in sig_ids.items()}))
        if sid == pclk:
            prev_clk = v
        last_t = t
    return out


def pick_index(samples, *preds):
    """Index of the first sample matching pred, trying each pred in order."""
    for pred in preds:
        for i, (t, s) in enumerate(samples):
            try:
                if pred(s):
                    return i
            except (KeyError, IndexError, ValueError):
                continue
    raise SystemExit("event not found in this VCD -- run: make waves TEST=all")


def phase_marks(samples, i):
    """SETUP / ACCESS / DONE marks for the transfer that completes at sample i."""
    k = i
    while k > 0 and samples[k][1].get("penable") == "1":
        k -= 1
    setup = samples[max(0, k - 1)][1].get("penable")
    marks = [(samples[k][0], "ACCESS")]
    if setup == "0":
        marks.insert(0, (samples[k - 1][0] if k else samples[0][0], "SETUP"))
    marks.append((samples[i][0], "DONE"))
    return marks


def frame(samples, i, back=2, fwd=3):
    return (samples[max(0, i - back)][0],
            samples[min(len(samples) - 1, i + fwd)][0])


def segs(changes, sid, t0, t1, default="0"):
    """Piecewise-constant (start, end, value) list clipped to [t0, t1]."""
    pts = [(t, v) for t, v in changes.get(sid, []) if t <= t1]
    val = default
    clipped = []
    for t, v in pts:
        if t <= t0:
            val = v
        else:
            clipped.append((t, v))
    out, cur, start = [], val, t0
    for t, v in clipped:
        if v != cur:
            out.append((start, t, cur))
            start, cur = t, v
    out.append((start, t1, cur))
    return [(a, b, c) for a, b, c in out if b > a]


def num(v):
    try:
        return int(v.replace("x", "0"), 2)
    except (ValueError, AttributeError):
        return 0


# ------------------------------------------------------------------ drawing
def draw_panel(ax, title, changes, rows, t0, t1, marks=()):
    n = len(rows)
    ax.set_ylim(0, n + 0.35)
    ax.set_xlim(t0 / 1000.0, t1 / 1000.0)
    ax.set_yticks([n - i - 0.5 for i in range(n)])
    ax.set_yticklabels([r[0] for r in rows], fontfamily="monospace", fontsize=8.5)
    ax.tick_params(axis="x", labelsize=8)
    ax.tick_params(axis="y", length=0)
    ax.set_title(title, fontsize=10.5, loc="left", fontweight="bold", pad=14)
    ax.set_xlabel("time (ns)", fontsize=8)
    for side in ("top", "right", "left"):
        ax.spines[side].set_visible(False)
    ax.grid(axis="x", color="#e2e8f0", linewidth=0.6)
    ax.set_axisbelow(True)

    for i, (label, sid, kind) in enumerate(rows):
        base = n - i - 1
        lo, hi = base + 0.22, base + 0.74
        if kind == "bit":
            for a, b, v in segs(changes, sid, t0, t1):
                y = hi if v == "1" else lo
                if v not in ("0", "1"):
                    y = (lo + hi) / 2
                ax.plot([a / 1000.0, b / 1000.0], [y, y], color="#1d4ed8", lw=1.4,
                        solid_capstyle="butt")
                if b > a:
                    ax.plot([a / 1000.0, a / 1000.0], [lo, hi], color="#93c5fd", lw=0.8)
        elif kind == "bus":
            for a, b, v in segs(changes, sid, t0, t1, default="x" * 8):
                ax.add_patch(Rectangle((a / 1000.0, lo), (b - a) / 1000.0, hi - lo,
                                       facecolor="#eef2ff", edgecolor="#818cf8", lw=0.9))
                w = (b - a) / 1000.0
                if w > (t1 - t0) / 1000.0 / 22:
                    width = 2 if "addr" in label else 8
                    txt = f"0x{num(v):0{width}x}"
                    ax.text((a + b) / 2000.0, base + 0.48, txt, ha="center", va="center",
                            fontsize=6.8, family="monospace", color="#312e81")
        elif kind == "num":
            xs, ys, seg_vals = [], [], []
            for a, b, v in segs(changes, sid, t0, t1):
                xs += [a / 1000.0, b / 1000.0]
                ys += [num(v), num(v)]
                seg_vals.append(num(v))
            if ys:
                # the first segment is the value held before the event: the
                # scale follows what actually moves in this window
                m = max(max(seg_vals[1:] or seg_vals), 1)
                ax.plot(xs, [min(hi, lo + (hi - lo) * y / m) for y in ys],
                        color="#0f766e", lw=1.3)
                ax.text(xs[0], hi + 0.02, f"0..{m}", fontsize=6, color="#0f766e", va="bottom")
        ax.axhline(base, color="#f1f5f9", lw=0.5, zorder=0)

    for t, label in marks:
        ax.axvline(t / 1000.0, color="#f59e0b", lw=0.9, ls=(0, (4, 3)), zorder=0)
        ax.text(t / 1000.0, n + 0.08, label, fontsize=7.2, color="#b45309", rotation=0,
                ha="left", va="bottom")


def main():
    vcd = Path(sys.argv[1] if len(sys.argv) > 1 else "build/waves.vcd")
    out = Path(sys.argv[2] if len(sys.argv) > 2 else "docs/img/waveform.png")
    names, changes, _ = parse_vcd(vcd)

    def sid(path):
        for k, v in names.items():
            if k.endswith(path):
                return v
        raise SystemExit(f"signal {path} not in {vcd}")

    ids = dict(pclk=sid("tb_top.pclk"), psel=sid("tb_top.bus.psel"),
               penable=sid("tb_top.bus.penable"), pwrite=sid("tb_top.bus.pwrite"),
               paddr=sid("tb_top.bus.paddr"), pwdata=sid("tb_top.bus.pwdata"),
               prdata=sid("tb_top.bus.prdata"), pready=sid("tb_top.bus.pready"),
               pslverr=sid("tb_top.bus.pslverr"), irq=sid("tb_top.bus.irq"),
               en=sid("tb_top.dut.en"), pend=sid("tb_top.dut.irq_pend"),
               count=sid("tb_top.dut.count"))

    samples = sample_at_edges(names, changes, ids, 0)

    def completing(s):
        return s["psel"] == "1" and s["penable"] == "1" and s["pready"] == "1"

    def addr(s):
        return num(s["paddr"])

    w = pick_index(samples,
                   lambda s: completing(s) and s["pwrite"] == "1" and addr(s) == 0x08
                   and 1 <= num(s["pwdata"]) <= 20,
                   lambda s: completing(s) and s["pwrite"] == "1" and addr(s) == 0x08)
    r = pick_index(samples,
                   lambda s: completing(s) and s["pwrite"] == "0" and addr(s) == 0x04
                   and num(s["prdata"]) == 0x3,
                   lambda s: completing(s) and s["pwrite"] == "0" and addr(s) == 0x04)
    e = pick_index(samples, lambda s: completing(s) and s["pslverr"] == "1")
    iq = pick_index(samples, lambda s: s["irq"] == "1" and s["pend"] == "1")

    w0, w1 = frame(samples, w)
    r0, r1 = frame(samples, r)
    e0, e1 = frame(samples, e)
    # interrupt panel: from just before EN rises to a couple of cycles after irq
    en_rise = max(j for j in range(iq) if samples[j][1]["en"] == "0")
    i0, i1 = frame(samples, iq, back=iq - en_rise + 4, fwd=2)

    fig, axes = plt.subplots(2, 2, figsize=(17, 10.5), dpi=120)
    fig.patch.set_facecolor("white")

    def rows(*spec):
        return [(label.replace("_", "_"), ids[ids_key], kind) for label, ids_key, kind in spec]

    draw_panel(axes[0][0], "1  APB write — LOAD (0x08) <- data, zero wait states",
               changes,
               rows(("pclk", "pclk", "bit"), ("psel", "psel", "bit"),
                    ("penable", "penable", "bit"), ("pwrite", "pwrite", "bit"),
                    ("paddr", "paddr", "bus"), ("pwdata", "pwdata", "bus"),
                    ("pready", "pready", "bit"), ("pslverr", "pslverr", "bit")),
               w0, w1, phase_marks(samples, w))

    draw_panel(axes[0][1], "2  APB read — STATUS (0x04), slave drives PRDATA in the access phase",
               changes,
               rows(("pclk", "pclk", "bit"), ("psel", "psel", "bit"),
                    ("penable", "penable", "bit"), ("pwrite", "pwrite", "bit"),
                    ("paddr", "paddr", "bus"), ("prdata", "prdata", "bus"),
                    ("pready", "pready", "bit"), ("pslverr", "pslverr", "bit")),
               r0, r1, phase_marks(samples, r))

    draw_panel(axes[1][0], "3  Invalid address — PSLVERR asserted for the whole access phase",
               changes,
               rows(("pclk", "pclk", "bit"), ("psel", "psel", "bit"),
                    ("penable", "penable", "bit"), ("pwrite", "pwrite", "bit"),
                    ("paddr", "paddr", "bus"), ("prdata", "prdata", "bus"),
                    ("pslverr", "pslverr", "bit")),
               e0, e1, phase_marks(samples, e))

    draw_panel(axes[1][1], "4  Interrupt — COUNT reaches 0, IRQ_PEND latches, irq rises",
               changes,
               rows(("pclk", "pclk", "bit"), ("en", "en", "bit"),
                    ("irq_pend", "pend", "bit"), ("irq", "irq", "bit"),
                    ("count (dec)", "count", "num")),
               i0, i1,
               [(samples[iq][0], "irq rises")])

    fig.suptitle("timer_periph — APB3 transactions and interrupt event captured from build/waves.vcd",
                 x=0.012, ha="left", fontsize=13, fontweight="bold")
    fig.text(0.012, 0.012,
             "DUT: rtl/timer_periph.sv   |   bus: apb_if   |   driver: tb/lite (make waves TEST=all SEED=1)   |   "
             "pclk = 100 MHz, 10 ns period",
             fontsize=8, color="#64748b")
    fig.tight_layout(rect=(0, 0.03, 1, 0.95))
    out.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(out, facecolor="white")
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
