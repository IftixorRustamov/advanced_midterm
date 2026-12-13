# Worked example — the last Friday ticket

Fictional classroom story (not a real ticket service). It is the model every other file follows:
**person → action → visible result → saved-data result**.

| | |
|---|---|
| **Start** | Friday's concert has 20 unnumbered tickets; 19 confirmed bookings are saved. |
| **Action** | Alex and Emma both click **Book** while their requests overlap (Emma clicks before Alex's request finishes). |
| **Visible result** | One of them sees **Confirmed B42** with the concert details; the other sees **Sold out**. |
| **Saved-data result** | Exactly one new booking is saved (B42). The confirmed count for Friday is **20**, never 21. |

## Three related stories used across the baseline

1. **Last ticket** — above. Rule: capacity (R1).
2. **Repeat click** — Alex already has B42 and clicks Book again (slow app, second tab, refresh, retry).
   He gets **B42 back**; no second booking is saved. Rule: duplicates (R2).
3. **Missing reply** — the server saves B42 but the reply never reaches Alex's phone. He sees
   "We could not get a result". The booking may still exist, so the next step is **My bookings**, not
   another booking. Rule: meaning of Confirmed (R3) — the saved record decides, not the screen.

## A connected example (sold out)

> Given 20 confirmed bookings for Friday's 20 tickets, when Alex clicks Book, show **Sold out**,
> save **no** new booking and keep Friday's confirmed count at **20** (rule R1, capacity).

## Why the saved record matters

A click *asks* for a booking. The saved result *tells you* whether you have one. A green banner or an
email is only a message about the record; "Booking confirmed. Email pending" is a valid state.
