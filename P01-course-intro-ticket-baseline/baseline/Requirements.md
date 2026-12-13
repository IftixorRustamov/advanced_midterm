# Requirements — three actions, two rules, three quality concerns

Concert used in every example: **Friday**, capacity **20** unnumbered tickets. People are fictional.
Words in **bold** are defined in [Glossary.md](Glossary.md).

## 1. Three functional needs (start → action → visible result → saved-data result)

| ID | Start | Customer action | Visible result | Saved-data result |
|---|---|---|---|---|
| **N1 Availability** | Friday is listed with 19 confirmed bookings | Alex selects Friday | "1 ticket left" — current stated availability, **not** a promise that a later request will succeed | **No saved data changes** |
| **N2 Book** | Friday has capacity available (19 of 20 booked); Alex has no booking | Alex requests one ticket for Friday | **Confirmed**, with reference B42 and concert details | One booking B42 saved as Confirmed for Alex/Friday; count becomes **20** |
| **N3 Check status** | B42 is saved for Alex/Friday | Alex opens **My bookings** (also after restarting the app) | B42 shown as Confirmed for Friday | **No new booking is saved**; count stays 20 |

## 2. Booking rules (invariants)

| ID | Rule | Checked by |
|---|---|---|
| **R1 Capacity** | Confirmed bookings for a specific concert never exceed **that concert's capacity** (Friday: ≤ 20), including when requests overlap. | Last-ticket example (A1) |
| **R2 Duplicates** | In this first version, one customer has **at most one** confirmed booking for a specific concert. A repeated request returns the existing booking. | Repeat-click example (A3) |
| **R3 Meaning** | "Confirmed" refers to a **saved booking** giving one customer entry, not to an email or a green banner. | Missing-reply and email-failure examples |

These rules say *what must remain true*; they do not choose a database or a locking mechanism yet.

### Sold-out requirement

> **Given** 20 confirmed bookings for Friday's 20 tickets, **when** Alex clicks Book, **then** show
> "Sold out", **save no new booking** and keep the confirmed count at **20**.

Retold in my own words: "Friday is full at 20. Alex asks. He reads Sold out, nothing new is stored, the
list still has 20." Rule that applies: R1 capacity.

## 3. Three quality concerns (condition → action → observable result)

| ID | Concern | Condition | Action | Observable result | Status |
|---|---|---|---|---|---|
| **Q1 Accessibility** | keyboard-only use | Alex uses only a keyboard (no mouse) | selects Friday, requests a ticket, moves to the result | he completes the booking and can read the result text (Confirmed B42 / Sold out) | proposed |
| **Q2 Recovery** | missing reply | the reply to Alex's booking request does not arrive (timeout) | Alex opens My bookings before trying again | he sees B42's saved status (or that none exists) **before** making another request; no duplicate is created | proposed |
| **Q3 Clarity** | email failure | B42 is saved but the confirmation email could not be sent | Alex opens his booking | the screen shows "Booking confirmed. Email pending" — the two statuses are separate | proposed |
| Q4 Performance | response time | workload: **to agree** (e.g. how many customers book in the first minute of sales) | time a booking request | target: **to agree** — nothing has been measured; we do not claim the unbuilt app is fast | to agree |

## 4. Acceptance examples (planned checks — proposed, not observed)

| ID | Start | Action | Expected (passing) result |
|---|---|---|---|
| **A1 Last ticket** | 20 tickets, 19 confirmed | Alex and Emma request Friday with overlapping requests | one new Confirmed, one Sold out, final saved count **20** |
| **A2 Sold out** | 20 of 20 confirmed | Alex clicks Book | Sold out; no new booking; count 20 |
| **A3 Repeat click** | Alex has B42 | Alex clicks Book again | B42 returned; still one booking for Alex/Friday |
| **A4 Reopen** | B42 saved | Alex restarts and opens My bookings | same B42, Confirmed, Friday; count unchanged |

Two successful network replies would **not** prove R1 held: check each booking outcome **and** the
final saved count. See [Evidence-plan.md](Evidence-plan.md) for how each example becomes evidence.
