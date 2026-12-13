# P03 design notes

## Why design before code
Low-level design decides which classes the program has (Guest, Room, DateRange, Reservation,
ReservationStore, EmailSender, BookingService), what each one keeps and which methods it has, and
which class calls which, before anyone types code. Changing a box in a diagram is cheap; changing the
same decision in code that two screens already use is expensive. Example: the "already booked?" rule
lives once, in `DateRange.overlaps()`, so the website and the reception desk can never disagree.

## Where the methods live
- `cancel()` lives in **Reservation**, because cancelling only changes the reservation's own status
  (Confirmed → Cancelled); nothing is deleted, so the history stays in the store.
- `hasOverlap()` lives in **ReservationStore**, because only the store can see all reservations; it
  asks each one `blocks(room, stay)`, which in turn uses `DateRange.overlaps()`.
- `overlaps()` lives in **DateRange** (it only needs the two pairs of dates) and `reserve()` lives in
  **BookingService** (it runs the steps in order: check dates, check overlap, save, email, answer).

## Activity traces
- **Omar, R7, 13–15 November** (Maya has 12–14): first diamond "Check-out after check-in?" → Yes.
  Second diamond "A Confirmed booking shares a night?" → Yes, the night of the 13th. The request ends
  at "Unavailable · save nothing".
- **Nora, R7, 14–16 November** (Maya has 12–14): first diamond → Yes. Second diamond → No (Maya's
  last night is the 13th; Nora's first night is the 14th). Save the reservation as Confirmed → send
  the confirmation email → end: "Accepted + reservation id" (R102).
- **Omar, R8, 15–15 November**: first diamond "Check-out after check-in?" → No (15 is not after 15).
  The request ends at "InvalidDates · save nothing"; the second diamond is never reached.

## Prediction
Before running: Nora's line will be **Accepted R102**. She checks in on the 14th, the day Maya checks
out, so no night is shared; the id is R102 because R101 is already in the store
(`'R${101 + store.count}'`, and Omar's refused request saved nothing).

Result: the program printed `Nora books R7 14-16 Nov: Accepted R102`, as predicted.

## The race
Prediction: when Maya and Omar book R7 for 12–14 November at the same moment, R7 will end up with
**2** Confirmed reservations, because Omar's check runs while Maya's request is still waiting in the
500 ms pause (`slowStep`) between the check and the save, so it has not saved yet.

Real output of `dart run bin/hotel_booking.dart --race` (same result in 5 out of 5 runs):
```
Maya and Omar both book R7 for 12-14 Nov at the same moment...
Maya: Accepted R101
Omar: Accepted R102
Confirmed reservations for R7 on 12-14 Nov: 2
Double booking! Both requests checked before either one saved.
```

What happened: both requests asked the store "is R7 free?" before either one had saved, so both got
`false` and both saved a Confirmed reservation, which breaks R3. The problem sits between
`store.hasOverlap(room, stay)` and `store.save(reservation)` in `reserve()`: the
`await Future.delayed(slowStep)` between them lets the other request run, and nobody checks again
before saving (check-then-act race condition).

Timestamps from a real run of the same race, with a store that prints a line each time it is asked
and each time it saves (the program itself unchanged):
```
0.000 s  Maya clicks Book
0.006 s  hasOverlap(R7) -> false   (rows in store: 0)
0.113 s  Omar clicks Book
0.113 s  hasOverlap(R7) -> false   (rows in store: 0)
0.510 s  save(R101, Maya)   (rows in store: 1)
0.614 s  save(R102, Omar)   (rows in store: 2)
0.618 s  Maya: Accepted R101 | Omar: Accepted R102
Confirmed reservations for R7 on 12-14 Nov: 2
```
This matches the slide's timeline (checks at about 0.0 s and 0.1 s, saves at about 0.5 s and 0.6 s).
Dart runs both requests on one event loop, so there are no threads here: the `await` alone is enough
to interleave them. That is why a lock inside one program is not the real fix; P09 fixes it in the
database.

Self-review: I re-read this section against what the step asks for: a prediction, the real output,
and two sentences on what happened and between which two calls in `reserve()` it goes wrong. The two
calls were already named (`store.hasOverlap(room, stay)` and `store.save(reservation)`). The unclear
bit was the prediction. It said Omar's check runs while Maya's request "is still waiting in the slow
step", but "the slow step" is only explained further down. I changed it to "still waiting in the
500 ms pause (`slowStep`) between the check and the save".
