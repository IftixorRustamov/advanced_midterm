# Requirements: hotel booking app, version 1

Not in version 1: prices, payments, invoices, logins, housekeeping.

## R1 · Search
A guest or receptionist can list the rooms that are free for given dates.
Check: empty hotel, 12–14 November → R7, R8.
Proof (P07): GET /rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14 → 200 with R7 and R8 (docs/api-check.md, request 1).

## R2 · Book
A guest or receptionist can book a free room. The app answers with a reservation id.
Check: Maya books R7 for 12–14 November → Accepted R101.
Proof (P07): POST /reservations with docs/requests/maya-r7.json → 201 {"id":"R101",…} (request 2).

## R3 · No clash
A room never has two Confirmed bookings on the same night. Check-out must be after check-in.
Check: Omar asks for R7 on 13–15 → Unavailable. 15–15 → InvalidDates.
More examples:
- Omar R7 13–15 → Unavailable (night of the 13th is Maya's)
- Nora R7 14–16 → Accepted (she arrives on the day Maya leaves)
- Omar R8 15–15 → InvalidDates (no night at all)
- R8 is booked for 20–22 Nov: a guest asks R8 22–24 → Accepted (no shared night)
- R8 is booked for 20–22 Nov: a guest asks R8 21–23 → Unavailable (night of the 21st is shared)
Proof (P07): requests 3 and 4 in docs/api-check.md → 409 Unavailable and 400 InvalidDates.
Known gap: two requests at the same moment can still both pass the check (the race, `--race`); P09 fixes it.

## R4 · Cancel
A booking can be cancelled. It is kept as Cancelled and no longer blocks the room.
Check: Maya cancels R101 → R7 is free again for 12–14.
Proof (P07): DELETE /reservations/R101 → 204, the second DELETE → 404 NotFound; the row stays as Cancelled.

## R5 · View
A booking can be looked up by its id.
Check: R101 → Maya, R7, 12–14 November, Confirmed.
Proof (P07): the store's find(id) reads the row (used by cancel); the psql query in docs/api-check.md shows it.
The HTTP API has no GET /reservations/{id} yet: the P07 contract lists exactly three operations.

## R6 · Failed message
If the confirmation cannot be sent, the booking stays saved and Accepted, and the failure is reported.
Check: test "a failed confirmation keeps the booking"; over HTTP the answer carries "notificationFailed".
