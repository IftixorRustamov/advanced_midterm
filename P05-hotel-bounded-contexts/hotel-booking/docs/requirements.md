# Requirements: hotel booking app, version 1

Not in version 1: prices, payments, invoices, logins, housekeeping.
Dates are half-open: a stay of 12–14 November is the nights of the 12th and the 13th.

## R1 · Search
A guest or receptionist can list the rooms that are free for given dates.
Check: empty hotel, 12–14 November → R7, R8.
Proof: Free rooms 12-14 Nov: R7, R8

## R2 · Book
A guest or receptionist can book a free room. The app answers with a reservation id.
Check: Maya books R7 for 12–14 November → Accepted R101.
Proof: Maya books R7 12-14 Nov: Accepted R101

## R3 · No clash
A room never has two Confirmed bookings on the same night. Check-out must be after check-in.
Check: Omar asks for R7 on 13–15 → Unavailable. 15–15 → InvalidDates.

More examples:
- Maya R7 12–14 → Confirmed (already booked: nights of the 12th and 13th)
- Omar R7 13–15 → Unavailable (night of the 13th)
- Nora R7 14–16 → Accepted (no shared night: Maya checks out on the 14th)
- R8 is booked for 20–22 Nov. Omar R8 22–24 → Accepted (no shared night: check-in on the check-out day)
- R8 is booked for 20–22 Nov. Nora R8 19–21 → Unavailable (night of the 20th)

Proof: Omar books R7 13-15 Nov: Unavailable
Proof: Omar books R8 15-15 Nov: InvalidDates

## R4 · Cancel
A booking can be cancelled. It is kept as Cancelled and no longer blocks the room.
Check: Maya cancels R101 → R7 is free again for 12–14.
Proof: Maya cancels R101: True, then Free rooms 12-14 Nov: R7, R8

## R5 · View
A booking can be looked up by its id.
Check: R101 → Maya, R7, 12–14 November, Confirmed.
Proof: ReservationStore.find('R101') returns R101; the demo's cancel line uses it (Maya cancels R101: True).
The demo prints no separate "view" line, so this proof is the find() call that cancel goes through.

## R6 · Failed message
If the confirmation cannot be sent, the booking stays saved and Accepted, and the failure is reported.
Check: the email server is down while Maya books R7 for 12–14 November → Accepted R101, notificationFailed = true, 1 reservation saved.
Proof: test "a failed confirmation keeps the booking" passes (dart test).
