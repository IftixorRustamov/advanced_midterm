# Capacity estimate: hotel booking app

These are estimates from assumptions, not measurements. P08 measures the real app.

## Assumptions
| Assumption | Value | Reason |
|---|---|---|
| Visitors per day | 1,440 | the booking page today: about one visitor a minute |
| Searches per visitor | 20 | guests try several dates |
| Bookings per day | 20 | 40 rooms, most stays are two nights |
| Peak factor | 10 | Friday evenings and holiday sales |
| Queries per search | 40 | FindFreeRooms asks once per room |

## Results
| Number | Calculation | Result |
|---|---|---|
| Searches, average | 28,800 ÷ 86,400 s | 0.33 per second |
| Searches, peak | 0.33 × 10 | 3.33 per second = 200 a minute (S1) |
| Database queries, peak | 3.33 × 40 rooms | 133 per second |
| Storage | 20 × 365 × 600 bytes | 4.38 MB a year |
| Bandwidth, peak | 3.33 × 2 KB and 0.17 × 2 MB | search 6.67 KB/s, photos 333 KB/s |

## How each number is calculated
- Searches a day: 1,440 visitors × 20 searches = 28,800. A day has 24 × 60 × 60 = 86,400 seconds,
  so 28,800 ÷ 86,400 = 0.33 searches a second on average.
- Peak: 0.33 × 10 = 3.33 searches a second; × 60 = 200 searches a minute. This agrees with the first
  line of docs/l04-notes.md and with S1 (200 guests within one minute).
- Database queries at the peak: every search asks one overlap question per room (BookingService.findFreeRooms),
  so 3.33 × 40 = 133 queries a second, almost all of them from searches (20 bookings a day are 0.002 a second).
- Storage: one reservations row (id, name, email, room, two dates, status, plus index and row overhead) is
  taken as 600 bytes: 20 × 365 × 600 = 4,380,000 bytes = 4.38 MB a year. Storage is not a problem.
- Bandwidth: a search answer is about 2 KB of JSON, so 3.33 × 2 KB = 6.67 KB/s. Visitors at the peak are
  1,440 ÷ 86,400 × 10 = 0.17 a second; if each loads 2 MB of room photos once, that is 0.17 × 2 MB = 333 KB/s.
  Photos, not the API, use the bandwidth; they would go to a CDN, not through this app.

## What the estimate decides
133 database queries a second at the peak, for answers that change only when someone books or cancels:
the search is the first thing to measure and, if needed, to cache (P08). Bookings are rare and must be exact.

## To measure later
- p95 of 1,000 searches for 12–14 Nov, target ≤ 1 s (S1): P08.
- Database queries per search (GET /stats): P08.

## Measured in P08 (docs/cache-experiment.md)
- p95 of 1,000 searches for 12–14 Nov: 5.6 ms without the cache (first run, 2.3–2.4 ms once warm) and
  2.7 ms with it (2.3–3.6 ms over three runs). S1 (≤ 1 s) is met, with two rooms and one user.
- Database queries per search: 2 without the cache (one per room, as the estimate said: 2,000 for
  1,000 searches); with the cache 2 for the whole 1,000 (one miss, 999 hits).
