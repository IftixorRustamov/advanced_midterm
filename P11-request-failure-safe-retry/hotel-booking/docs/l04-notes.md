# L04 notes

My three answers from L04 (system design). Every number here is an estimate from assumptions,
not a measurement. The full calculation is in docs/capacity.md (P07), and P08 measured the real app.

## 1. The peak
1,440 visitors a day × 20 searches = 28,800 searches a day ÷ 86,400 s = 0.33 searches a second
on average; × 10 at the peak = **3.33 searches a second = 200 a minute** (S1).
With FindFreeRooms asking the database once per room, 40 rooms make that about 133 database
queries a second at the peak, almost all from searches. So the number of rooms multiplies the
load, not only the number of guests.

## 2. How one request travels
Guest's browser → HTTP request (`GET /rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14`)
→ an app instance on http://localhost:5080 → the endpoint checks the dates and calls
BookingService.FindFreeRooms → one overlap question per room to the database → the answer
goes back as JSON with status 200. Errors come back as problem details with three keys
(`title`, `status`, `detail`); clients compare `title`. A long list is paged with a cursor
(`limit` and `after`, the answer carries `next`).

## 3. What the console app cannot do yet, and when a cache helps
- No network entry: only the person at the laptop can use it (P07 adds the HTTP API).
- Data lost on restart: the reservations are a list in memory. An instance must be stateless
  and keep its data in a database, so any copy started at any time sees every booking (P07, PostgreSQL).
- Two copies do not share bookings: each has its own list, so both can accept R7 (scaling out comes later).
- A cache helps the search: it is read far more often than it changes (only a booking or a cancel
  changes it). The risk is a stale copy, so the booking must always read the source of truth,
  the database, never the cache (P08).
