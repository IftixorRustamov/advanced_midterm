Peak: 3.33 searches a second = 200 a minute (1,440 visitors × 20 searches ÷ 86,400 s × peak factor 10).

# L04 notes: three answers

## 1 · How busy is the app at the peak?
I got 3.33 searches a second, 200 a minute, which is the same number as S1 (200 guests search within
one minute). With 40 rooms each search asks the store 40 questions, so the database gets about
133 questions a second, nearly all of them from searches.

## 2 · How does one request travel?
Browser or curl → HTTP request to the app's address (GET /rooms/availability?checkIn=…&checkOut=…)
→ the web framework routes it to an endpoint → the endpoint checks the input and calls BookingService
→ BookingService asks the store → the store asks the database → the answer goes back as an HTTP status
and a JSON body (201, 409, 400, 404 with problem details).

## 3 · What goes wrong with the P06 app if we start two copies?
Each copy keeps its own list of reservations in memory, so both copies can accept Maya and Omar for R7
on the same nights, and stopping a copy deletes its bookings. So the copies have to be stateless and
share one database (Twelve-Factor VI). P07 moves the reservations into PostgreSQL. That does not fix
the race inside one database; I leave that for P09.
