# API check: seven requests against PostgreSQL

Ports: this folder runs the app on http://localhost:8008 and PostgreSQL on 5438 and Redis on 6388 (`.env`); the course
slides use 5080 and 5432. On Windows type `curl.exe` instead of `curl`.

Start from an empty database, then start the app in a second terminal:

```text
docker compose down -v
docker compose up -d
dart run bin/main.dart
```

Run each request from the hotel-booking folder. curl prints the body, then the status code.
A ✓ after a request means the answer was exactly the expected one. The answers below were pasted
from a real run on 13 December 2026 (macOS, Dart 3.13.5, postgres:18 and redis:8 in Docker; re-run in the P08 folder with the cache and invalidation on).

## 1. Search 12–14 Nov: R7 and R8 are free ✓

```text
curl -s -w "\n%{http_code}\n" "http://localhost:8008/rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14"
```

Answer (expected and received):

```text
{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R7","type":"Standard"},{"number":"R8","type":"Deluxe"}],"next":null}
200
```

## 2. Maya books R7 for 12–14 Nov ✓

```text
curl -s -w "\n%{http_code}\n" -X POST -H "Content-Type: application/json" --data "@docs/requests/maya-r7.json" http://localhost:8008/reservations
```

Answer (expected and received):

```text
{"id":"R101","status":"Confirmed","notificationFailed":false}
201
```

## 3. Omar asks for R7 for 13–15 Nov: the night of the 13th is Maya’s ✓

```text
curl -s -w "\n%{http_code}\n" -X POST -H "Content-Type: application/json" --data "@docs/requests/omar-r7.json" http://localhost:8008/reservations
```

Answer (expected and received):

```text
{"title":"Unavailable","status":409,"detail":"The room is booked for at least one night of this stay."}
409
```

## 4. Omar asks for R8 for 15–15 Nov: no night at all ✓

```text
curl -s -w "\n%{http_code}\n" -X POST -H "Content-Type: application/json" --data "@docs/requests/omar-r8.json" http://localhost:8008/reservations
```

Answer (expected and received):

```text
{"title":"InvalidDates","status":400,"detail":"checkOut must be after checkIn."}
400
```

## 5. Search 12–14 Nov again: only R8 is free ✓

```text
curl -s -w "\n%{http_code}\n" "http://localhost:8008/rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14"
```

Answer (expected and received):

```text
{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R8","type":"Deluxe"}],"next":null}
200
```

## 6. Cancel R101 ✓

```text
curl -s -w "\n%{http_code}\n" -X DELETE http://localhost:8008/reservations/R101
```

Answer (expected and received):

```text

204
```

## 7. Cancel R101 a second time ✓

```text
curl -s -w "\n%{http_code}\n" -X DELETE http://localhost:8008/reservations/R101
```

Answer (expected and received):

```text
{"title":"NotFound","status":404,"detail":"There is no confirmed reservation R101."}
404
```

## Restart check: the booking survives

## 8. Maya books R7 for 12–14 Nov again ✓

```text
curl -s -w "\n%{http_code}\n" -X POST -H "Content-Type: application/json" --data "@docs/requests/maya-r7.json" http://localhost:8008/reservations
```

```text
{"id":"R102","status":"Confirmed","notificationFailed":false}
201
```

## 9. Stop the app (Ctrl+C in its terminal) and start it again ✓

Checked that nothing listened on port 8008 any more, then `dart run bin/main.dart` printed
`Listening on http://localhost:8008` again.

## 10. After the restart, search 12–14 Nov: R7 is still booked ✓

```text
curl -s -w "\n%{http_code}\n" "http://localhost:8008/rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14"
```

```text
{"checkIn":"2026-11-12","checkOut":"2026-11-14","rooms":[{"number":"R8","type":"Deluxe"}],"next":null}
200
```

R7 is still booked after the restart: the reservation lives in PostgreSQL, not in the app's memory.

## The reservations table after the restart check

```text
docker compose exec db psql -U hotel -d hotel -c "SELECT id, guest_name, room, check_in, check_out, status FROM reservations ORDER BY id;"

  id  | guest_name | room |  check_in  | check_out  |  status   
------+------------+------+------------+------------+-----------
 R101 | Maya       | R7   | 2026-11-12 | 2026-11-14 | Cancelled
 R102 | Maya       | R7   | 2026-11-12 | 2026-11-14 | Confirmed
(2 rows)
```

## More checks of the contract (same run)

```text
GET /rooms/availability?checkIn=2026-11-20&checkOut=2026-11-22&limit=1
200 {"checkIn":"2026-11-20","checkOut":"2026-11-22","rooms":[{"number":"R7","type":"Standard"}],"next":"R7"}

POST /reservations  {"room":"R99",…}
400 {"title":"UnknownRoom","status":400,"detail":"There is no room R99."}

POST /reservations  body: not json
400 {"title":"InvalidRequest","status":400,"detail":"The body must be JSON with guestName, guestEmail, room, checkIn and checkOut."}

GET /rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14&limit=0
400 {"title":"InvalidRequest","status":400,"detail":"limit must be a whole number from 1 to 100."}
```
