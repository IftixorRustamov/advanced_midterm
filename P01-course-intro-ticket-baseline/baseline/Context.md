# Context sketch — who talks to the Ticket app

One box is the system we plan. Everyone else is **outside**. Every arrow has a direction and a message.
Internal modules (Booking, Storage, Notification) are deliberately **not** in this outside sketch; they
are listed separately below. Editable version: [context-sketch.drawio](context-sketch.drawio)
(open in app.diagrams.net).

```
                         (1) booking request / My bookings request
   +--------------+  --------------------------------------------->  +------------------+
   |  Customer    |                                                    |                  |
   | (Alex, Emma) |  <---------------------------------------------   |                  |
   +--------------+    (2) booking result: Confirmed B42 / Sold out    |                  |
                                                                       |                  |
   +--------------+    (3) request Friday's confirmed list             |                  |
   |  Organiser   |  --------------------------------------------->   |    TICKET APP    |
   |   Claire     |  <---------------------------------------------   |   (our system)   |
   +--------------+    (4) accurate confirmed-booking list (<= 20)     |                  |
                                                                       |                  |
   +--------------+    (5) look up booking B42                         |                  |
   |   Support    |  --------------------------------------------->   |                  |
   |   Daniel     |  <---------------------------------------------   |                  |
   +--------------+    (6) B42 details and status (no new booking)     +------------------+
                                                                          |          ^
                                         (7) send confirmation for B42    |          | (8) sent / failed
                                                                          v          |
                                                                       +------------------+
                                                                       |  Email provider  |
                                                                       +------------------+
```

| # | From → To | Message |
|---|---|---|
| 1 | Customer → Ticket app | booking request (or "show My bookings") |
| 2 | Ticket app → Customer | booking result: Confirmed with reference, or Sold out |
| 3 | Claire → Ticket app | request Friday's confirmed list |
| 4 | Ticket app → Claire | accurate confirmed-booking list from saved data |
| 5 | Daniel → Ticket app | look up booking B42 |
| 6 | Ticket app → Daniel | B42 details and status (read-only) |
| 7 | Ticket app → Email provider | send confirmation for B42 |
| 8 | Email provider → Ticket app | sent or failed (failure → "Email pending", booking unchanged) |

## Inside the box (module jobs, drawn later — not part of the context sketch)

| Module | One job | Does **not** |
|---|---|---|
| Booking | decides whether to confirm a request (R1, R2) | send email |
| Storage | remembers the booking and its status | decide capacity |
| Notification | tries to deliver the email about a saved booking | decide who gets the last ticket |

All three can live in **one application**; they do not need separate computers
(see [decisions/Decision-001-one-app.md](decisions/Decision-001-one-app.md)).
