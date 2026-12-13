# Requirements: hotel booking app, version 1

Not in version 1: prices, payments, invoices, logins, housekeeping.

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
- Omar R7 13–15 → Unavailable (night of the 13th is Maya's)
- Nora R7 14–16 → Accepted (she arrives the day Maya leaves)
- Omar R8 15–15 → InvalidDates (no night at all)
- R8 is booked 20–22 Nov: a guest asks R8 22–24 → Accepted (no shared night)
- R8 is booked 20–22 Nov: a guest asks R8 21–23 → Unavailable (night of the 21st)
Proof: Omar books R7 13-15 Nov: Unavailable
Proof under concurrency (P09): two bookings for R7 12–14 sent at the same moment, to two
instances of the app → one 201 and one 409, one Confirmed row (docs/interleaving.md).

## R4 · Cancel
A booking can be cancelled. It is kept as Cancelled and no longer blocks the room.
Check: Maya cancels R101 → R7 is free again for 12–14.
Proof: Maya cancels R101: True, then Free rooms 12-14 Nov: R7, R8

## R5 · View
A booking can be looked up by its id.
Check: R101 → Maya, R7, 12–14 November, Confirmed.
Proof: the store's find('R101') answers Maya's reservation (used by cancel; psql shows the row).

## R6 · Failed message
If the confirmation cannot be sent, the booking stays saved and Accepted, and the failure is reported.
Check: the test "a failed confirmation keeps the booking": Accepted R101, notificationFailed true.
P10: with the queue in front, the confirmation is sent after the response. A confirmation refused by a
full queue is counted in `notificationsRejected` on GET /stats instead of being reported in the
response (docs/adr-004-notification-concurrency.md).
