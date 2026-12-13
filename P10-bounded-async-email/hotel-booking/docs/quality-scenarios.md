# Quality scenarios

## Stakeholders

| Who | What they care about |
|---|---|
| Guest | Finds a free room quickly; never loses a booking |
| Receptionist | Never promises one room twice; can cancel at the desk |
| Hotel manager (domain expert) | Knows the rules; wants deposits and SMS soon |
| Development team | Can change one area without breaking the others |
| Email/SMS and payment providers | Outside systems that can be slow or down |

## S1 · Performance: the search at the peak

| Part | S1 |
|---|---|
| Source | 200 guests |
| Stimulus | They search free rooms for 12–14 Nov |
| Environment | Within one minute, normal running |
| Artifact | The free-room search (BookingService.findFreeRooms, GET /rooms/availability) |
| Response | Correct free rooms |
| Measure | p95 response ≤ 1 second |
| Checked in | P08 (cache, docs/cache-experiment.md), P23 (load test) |

## S2 · Data integrity: no double booking

| Part | S2 |
|---|---|
| Source | 100 pairs of guests |
| Stimulus | Each pair books the same room and nights at the same moment |
| Environment | Two instances of the app sharing one PostgreSQL |
| Artifact | BookingService.reserve and the reservations table |
| Response | One booking of each pair is Confirmed, the other is refused with 409 |
| Measure | Exactly one Confirmed reservation per pair; 0 double bookings |
| Checked in | P09: `dart run tool/compare_repairs.dart --pairs 100` — with the exclusion constraint: 100 × 201, 100 × 409, 0 double-booked nights (docs/interleaving.md) |

## S3 · Availability: a failed message keeps the booking

| Part | S3 |
|---|---|
| Source | The email provider |
| Stimulus | It stops answering |
| Environment | For 10 minutes, during normal bookings |
| Artifact | BookingService.Reserve and the notification sender |
| Response | Every valid booking is still Accepted and saved; the failed message is reported |
| Measure | 0 lost bookings; every failed message is counted |
| Checked in | P04 (R6 test, done) and P10: with a 1 s sender and a full queue, 30 of 30 bookings answered 201 and were saved, and the 19 refused confirmations were counted in `notificationsRejected` (docs/queue-trace.md). A refused or killed-process confirmation is counted or lost, not reported in the booking response (ADR-004). |

## S4 · Security: nobody reads another guest's reservation

| Part | S4 |
|---|---|
| Source | A guest |
| Stimulus | Tries 100 times to read another guest's reservation |
| Environment | Normal running, logged in as themselves |
| Artifact | Looking up a reservation by id |
| Response | Every attempt is refused |
| Measure | 0 reservations shown to the wrong guest |
| Checked in | P21 |

## S5 · Modifiability: SMS confirmations

| Part | S5 |
|---|---|
| Source | The hotel manager |
| Stimulus | Asks for SMS confirmations |
| Environment | At development time |
| Artifact | The notification sender |
| Response | SMS is added without touching the booking rule |
| Measure | BookingService is not edited; at most 2 files change |
| Checked in | P04 (SMS sender, done) |

## S6 · Sustainability: energy per search

| Part | S6 |
|---|---|
| Source | The development team |
| Stimulus | Runs the same 1,000 searches before and after a change |
| Environment | The same laptop, normal running |
| Artifact | The free-room search |
| Response | The change answers the same searches with less work |
| Measure | At least 20% fewer watt-hours per 1,000 completed searches |
| Checked in | P08 (database queries per 1,000 searches: 2,000 → 2), P24 |

## S7 · Performance: a booking does not wait for the email (P10)

| Part | S7 |
|---|---|
| Source | A guest |
| Stimulus | Books a free room while the mail server takes 1 s per email |
| Environment | Normal running, and a burst of 30 bookings |
| Artifact | POST /reservations and the notification sender |
| Response | 201 as soon as the reservation is committed; the email is sent afterwards |
| Measure | A booking answers in under 100 ms. Measured: 1.08 s before, about 7 ms after; 30 bookings 30.6 s before, 0.3 s after |
| Checked in | P10 (docs/queue-trace.md, the test "a booking does not wait for a slow confirmation") |
