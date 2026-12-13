# Requirements: hotel booking app, version 1

Each requirement has a Check line (the example that tests it) and a Proof line
(the line of `dart run bin/main.dart --demo` output, or the test, that shows it works).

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
- Maya R7 12–14 → Confirmed (already booked: the nights of the 12th and 13th)
- Omar R7 13–15 → Unavailable (night of the 13th)
- Nora R7 14–16 → Accepted (no shared night: she checks in the day Maya checks out)
- R8 is already booked for 20–22 November. Omar R8 22–24 → Accepted (no shared night: 22nd is the check-out day)
- R8 is already booked for 20–22 November. Nora R8 21–23 → Unavailable (night of the 21st)

Proof: Omar books R7 13-15 Nov: Unavailable
Proof: Nora books R7 14-16 Nov: Accepted R102
Proof: Omar books R8 15-15 Nov: InvalidDates

## R4 · Cancel
A booking can be cancelled. It is kept as Cancelled and no longer blocks the room.
Check: Maya cancels R101 → R7 is free again for 12–14.
Proof: Maya cancels R101: True, then Free rooms 12-14 Nov: R7, R8

## R5 · View
A booking can be looked up by its id.
Check: R101 → Maya, R7, 12–14 November, Confirmed.
Proof: Maya cancels R101: True (BookingService.cancel finds R101 by its id through ReservationStore.find; without the lookup it would answer False)

## R6 · Failed message
If the confirmation cannot be sent, the booking stays saved and Accepted, and the failure is reported.
Check: Maya books R7 for 12–14 November while the sender fails → Accepted R101, notificationFailed = true, and R101 is in the store.
Proof: the test "a failed confirmation keeps the booking" in test/booking_service_test.dart passes (FakeNotificationSender(fail: true)).
