# Example → requirement → evidence plan

Evidence labels from the slides:
**Proposed** = we plan a check. **Simulated** = we watched a model. **Observed** = we ran a particular app
and recorded its result. For the workshop itself everything is *proposed*; the only things run were the
classroom model and the optional illustrative prototype in `../prototype/` (not the future app).

| Example | Requirement / rule | Planned evidence (what to record later) | Label today |
|---|---|---|---|
| Last ticket: 19/20, Alex and Emma overlap (A1) | N2, **R1 capacity** | Inputs (capacity 20, 19 booked, two overlapping requests), app version, each customer's result, **final saved count** — two successful replies alone prove nothing | **Proposed** for the real app. **Simulated** in the prototype: `dart run` printed `Alex -> Confirmed B42`, `Emma -> Sold out (no booking saved)`, `Final confirmed count: 20/20` |
| Broken stale-check model (both see 19, both save) | R1 violated | Shows *how* overselling can happen | **Simulated** — classroom model; prototype's `StaleCheckTicketOffice` printed `saved bookings: 21 for 20 tickets`. Not a database test |
| Sold out: 20/20, Alex clicks Book (A2) | **R1**, sold-out requirement | Result text + saved count stays 20 + no record for Alex | Proposed (prototype test A2 passes — illustrative only) |
| Repeat click: Alex has B42, clicks again (A3) | **R2 duplicates** | Second response returns B42; count of Alex's Friday bookings = 1 | Proposed (prototype test A3 passes — illustrative only) |
| Reopen My bookings after restart (A4) | N3, **R3 meaning** | Same reference, concert and status after restart; count unchanged | Proposed (prototype reloads from a JSON file — illustrative only) |
| Missing reply (timeout) | Q2 recovery, R3 | Force a lost reply; check My bookings shows the saved status before a retry; no duplicate | Proposed |
| Email fails for B42 | Q3 clarity, R3 | Show "Booking confirmed. Email pending"; retry email keeps B42 unchanged | Proposed |
| Keyboard-only booking | Q1 accessibility | Complete N1→N2→result using only Tab/Enter; record browser and result | Proposed |
| Response time | Q4 performance | Agree workload and target with Claire first, then time the same work | **To agree** — no number exists |

What we will keep for every real check later: inputs, app version, expected result, actual result and
limits (what the check did not cover).
