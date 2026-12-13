# Requirements: hotel booking app, version 1 (R1–R5 from P03, R6 added in P04)

Date rule: a stay is a half-open range. 12–14 November means the nights of the 12th and the 13th;
the guest checks out on the 14th, so a new guest can check in that same day.

Not in version 1: prices, payments, invoices, logins, housekeeping.

## R1 · Search
A guest or receptionist can list the rooms that are free for given dates.
Check: empty hotel, 12–14 November → R7, R8.
Proof: `Free rooms 12-14 Nov: R7, R8`

## R2 · Book
A guest or receptionist can book a free room. The app answers with a reservation id.
Check: Maya books R7 for 12–14 November → Accepted R101.
Proof: `Maya books R7 12-14 Nov: Accepted R101`

## R3 · No clash
A room never has two Confirmed bookings on the same night. Check-out must be after check-in.
Check: Omar asks for R7 on 13–15 → Unavailable. 15–15 → InvalidDates.
Proof: `Omar books R7 13-15 Nov: Unavailable`
Proof: `Omar books R8 15-15 Nov: InvalidDates`

More examples:
- Maya R7 12–14 → Confirmed (already booked; nights of the 12th and 13th)
- Omar R7 13–15 → Unavailable (night of the 13th)
- Nora R7 14–16 → Accepted (no shared night: Maya leaves on the 14th)
- R8 is already booked for 20–22 November. Omar R8 22–24 → Accepted (check-in on the check-out day, no shared night)
- R8 is already booked for 20–22 November. Nora R8 21–23 → Unavailable (night of the 21st)

Proof for the examples (real output; the R7 rows and the R8 rows each start from an empty store):
```
R3 Maya R7 12-14 Nov: Accepted R101
R3 Omar R7 13-15 Nov: Unavailable
R3 Nora R7 14-16 Nov: Accepted R102
R3 setup: R8 20-22 Nov: Accepted R101
R3 Omar R8 22-24 Nov: Accepted R102
R3 Nora R8 21-23 Nov: Unavailable
```

Known gap: R3 holds for one request at a time, but **not** when two requests arrive at the same
moment. `dart run bin/main.dart --race` (P03: `bin/hotel_booking.dart --race`) prints
`Confirmed reservations for R7 on 12-14 Nov: 2` (see design-notes.md, "The race"). Fixed in P09.

## R4 · Cancel
A booking can be cancelled. It is kept as Cancelled and no longer blocks the room.
Check: Maya cancels R101 → R7 is free again for 12–14.
Proof: `Maya cancels R101: True` followed by `Free rooms 12-14 Nov: R7, R8`

## R5 · View
A booking can be looked up by its id.
Check: R101 → Maya, R7, 12–14 November, Confirmed.
Proof (real output of a lookup in a store that holds Maya's booking):
`R5 find R101: Maya, R7, 12-14 November, confirmed`
(an unknown id gives `R5 find R999: null`). The demo also uses the lookup inside
`Maya cancels R101: True`: `cancel` first calls `store.find('R101')`.

Since P04 every Proof line above is also locked by a characterization test in
`test/booking_service_test.dart` (R1/R4: "cancelling frees the room again"; R2: "Maya gets R7 when it
is free"; R3: "Omar is refused when a night is shared", "Nora can arrive on the day Maya leaves",
"check-out must be after check-in"). After the refactoring the demo still prints the same lines
(the P03 and P04 demo output are identical, see design-notes.md, "Proof").

## R6 · Failed message
If the confirmation cannot be sent, the booking stays saved and Accepted, and the failure is reported.
Check: the sender fails ("The mail server is down.") while Maya books R7 for 12–14 November →
Accepted R101, `notificationFailed` is true, and the store still holds 1 reservation.
Proof: `dart test` runs `a failed confirmation keeps the booking` and finishes with
`00:00 +8: All tests passed!`.
Before the change in `reserve()` the same test failed with `Bad state: The mail server is down.`
(the red and green runs are quoted in design-notes.md, "Feel the benefit").
