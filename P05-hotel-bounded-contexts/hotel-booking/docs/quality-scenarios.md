# Quality scenarios

## Stakeholders

| Who | What they care about |
|---|---|
| Guest | Finds a free room quickly; never loses a booking |
| Receptionist | Never promises one room twice; can cancel at the desk |
| Hotel manager (domain expert) | Knows the rules; wants deposits and SMS soon |
| Development team | Can change one area without breaking the others |
| Email/SMS and payment providers | Outside systems that can be slow or down |

## S3 · Availability: a failed message keeps the booking

| Part | S3 |
|---|---|
| Source | The email provider |
| Stimulus | It stops answering |
| Environment | For 10 minutes, during normal bookings |
| Artifact | BookingService.reserve and the notification sender |
| Response | Every valid booking is still Accepted and saved; the failed message is reported |
| Measure | 0 lost bookings; every failed message is counted |
| Checked in | P04 (R6 test, done) and P10 |

## S1 · Performance: searching free rooms under load

| Part | S1 |
|---|---|
| Source | 200 guests |
| Stimulus | They search free rooms for 12–14 Nov |
| Environment | Within one minute, normal operation |
| Artifact | The free-room search in BookingService (findFreeRooms) |
| Response | Every guest gets the correct list of free rooms |
| Measure | p95 response time ≤ 1 second; 0 wrong room lists |
| Checked in | P08 (cache) and P23 (load test) |

## S2 · Data integrity: no double booking

| Part | S2 |
|---|---|
| Source | 100 pairs of guests |
| Stimulus | Each pair books the same room for the same nights at the same moment |
| Environment | Concurrent requests, normal operation |
| Artifact | BookingService.reserve and the reservation store |
| Response | Exactly one reservation of each pair is Confirmed; the other is Unavailable |
| Measure | 100 Confirmed reservations (one per pair); 0 double bookings |
| Checked in | P09 |

Today the race demo (`dart run bin/main.dart --race`) still breaks S2: it prints 2 Confirmed reservations
for R7 on 12–14 Nov. That is expected until P09.

## S4 · Security: a guest sees only their own reservations

| Part | S4 |
|---|---|
| Source | A guest (logged in as themselves) |
| Stimulus | Tries 100 times to read another guest's reservation (for example by guessing ids R101, R102 …) |
| Environment | Normal operation, through the public API |
| Artifact | The "view a booking" path (R5) and its access check |
| Response | Every attempt is refused; the guest only ever sees their own reservations |
| Measure | 0 of 100 attempts show a reservation to the wrong guest |
| Checked in | P21 |

## S5 · Modifiability: adding SMS confirmations

| Part | S5 |
|---|---|
| Source | The hotel manager |
| Stimulus | Asks for SMS confirmations as well as email |
| Environment | At development time, on the existing app |
| Artifact | The notification code and BookingService |
| Response | SMS is added as a new sender class; BookingService is not edited |
| Measure | 0 lines changed in BookingService; at most 2 files change |
| Checked in | P04 (SMS sender and its test, done) |

## S6 · Sustainability: energy per completed search

| Part | S6 |
|---|---|
| Source | The development team |
| Stimulus | Makes a change to the free-room search (for example a cache) |
| Environment | The same 1,000 searches, run before and after the change on the same machine |
| Artifact | The free-room search path |
| Response | The same correct answers, using less energy per completed search |
| Measure | At least 20% fewer watt-hours per 1,000 completed searches |
| Checked in | P08 and P24 |

Energy is counted per completed search, not per hour, so a change that answers fewer searches cannot
look "greener" just because it did less work.
