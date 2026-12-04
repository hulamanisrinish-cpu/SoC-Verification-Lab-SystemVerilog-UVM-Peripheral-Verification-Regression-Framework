# Register map – `timer_periph` (APB3, 32-bit, zero wait-state)

| Offset | Name    | Access | Reset | Description |
|-------:|---------|:------:|------:|-------------|
| 0x00   | CTRL    | RW     | 0     | `[0] EN` start/stop timer, `[1] IRQ_EN` unmask interrupt. Bits 31:2 reserved (read 0). |
| 0x04   | STATUS  | mixed  | 0     | `[0] RUNNING` (RO, mirrors EN). `[1] IRQ_PEND` (W1C, set by timer event). |
| 0x08   | LOAD    | RW     | 0     | Reload value. Period = LOAD + 1 cycles. |
| 0x0C   | COUNT   | RO     | 0     | Current count. Writes ignored (no error). |
| 0x10   | SCRATCH | RW     | 0     | General-purpose R/W register. |

* Any other address (including unaligned) → `PSLVERR=1` in the access phase, no state change, reads return 0.
* `irq = IRQ_PEND & IRQ_EN`.
* EN 0→1 loads `COUNT <= LOAD`. While EN: `COUNT` decrements; at 0, `IRQ_PEND <= 1` and `COUNT <= LOAD`.
* If a W1C write and a timer event occur on the same edge, the timer event wins.
* `LOAD = 0` → an interrupt event every cycle.

## Verification plan (feature → check → where)

| Feature | Checked by | Covered by |
|---|---|---|
| Reset values | `smoke` / `smoke_test`, `a_no_x_outputs` | reg × rw cross |
| R/W registers, reserved bits | scoreboard + `reg_rw` / `reg_test` | cp_addr × cp_rw, cp_ctrl |
| RO fields (COUNT, RUNNING) | `reg_rw` directed compares | cp_addr × cp_rw |
| W1C semantics (incl. "0 doesn't clear") | `timer_irq` / `irq_test` (found via mutation `BUG_W1C`) | cp_w1c × cp_irq |
| Address decode / PSLVERR | scoreboard, `bad_addr`, `a_pslverr_only_in_access` | cp_addr × cp_err |
| Timer period and irq line | `timer_irq` (cycle-accurate), `a_count_decrements`, `a_irq_definition` | cp_load, cp_irq |
| APB protocol | `a_setup_then_access`, `a_ctrl_stable`, `a_no_penable_without_psel` | back-to-back / idle mix |
