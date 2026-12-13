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
| Artifact | BookingService.Reserve and the notification sender |
| Response | Every valid booking is still Accepted and saved; the failed message is reported |
| Measure | 0 lost bookings; every failed message is counted |
| Checked in | P04 (R6 test, done) and P10 |

Evidence: P04 test "a failed confirmation keeps the booking"; P10 `docs/queue-trace.md`
(bookings succeed while confirmations are refused and counted in `notificationsRejected`).

## S1 · Performance: searching free rooms at the peak

| Part | S1 |
|---|---|
| Source | 200 guests |
| Stimulus | They search free rooms for 12–14 Nov |
| Environment | Within one minute (the estimated peak in docs/capacity.md) |
| Artifact | The free-room search in BookingService (FindFreeRooms), behind GET /rooms/availability |
| Response | Every search answers with the correct free rooms |
| Measure | p95 response ≤ 1 second |
| Checked in | P08 (cache), P23 (load test) |

Evidence: P08 `docs/cache-experiment.md` (1,000 searches without and with the cache).

## S2 · Data integrity: no double booking

| Part | S2 |
|---|---|
| Source | 100 pairs of guests |
| Stimulus | Each pair books the same room and nights at the same moment |
| Environment | Normal operation, one or more app instances sharing one database |
| Artifact | BookingService.Reserve and the reservation store |
| Response | One booking of each pair is Confirmed, the other is refused as Unavailable |
| Measure | Exactly one Confirmed reservation per pair; 0 double bookings |
| Checked in | P09 |

Evidence: P09 `docs/interleaving.md`, the race tool against two instances, and the exclusion
constraint `reservations_no_overlap` (ADR-003).

## S4 · Security: a guest cannot read someone else's booking

| Part | S4 |
|---|---|
| Source | A guest |
| Stimulus | Tries 100 times to read another guest's reservation |
| Environment | Normal operation, over the public API |
| Artifact | The reservation lookup (view a booking) |
| Response | Every attempt is refused; only the owner sees the reservation |
| Measure | 0 reservations shown to the wrong guest |
| Checked in | P21 |

## S5 · Modifiability: adding SMS confirmations

| Part | S5 |
|---|---|
| Source | The hotel manager |
| Stimulus | Asks for SMS confirmations as well as email |
| Environment | During development, with the P04 design |
| Artifact | The notification sender and BookingService |
| Response | SMS is added as a new class behind NotificationSender; BookingService is not edited |
| Measure | BookingService is not edited; at most 2 files change |
| Checked in | P04 (SMS sender, done) |

Evidence: P04 `SmsNotificationSender` and its test "SMS confirmations need no change to BookingService".

## S6 · Sustainability: less energy per search

| Part | S6 |
|---|---|
| Source | The development team |
| Stimulus | Changes the search (for example adds a cache) |
| Environment | The same 1,000 searches, before and after the change |
| Artifact | The free-room search and the database behind it |
| Response | The same correct answers for less energy |
| Measure | At least 20% fewer watt-hours per 1,000 completed searches |
| Checked in | P08, P24 |

Evidence so far: P08 `docs/cache-experiment.md` counts database queries per 1,000 searches
(a proxy for work done); watt-hours are measured in P24.
