# L04 notes

My three answers from L04.

1. The peak: 3.33 searches a second = 200 a minute (S1). Each search asks once per room, so with
   40 rooms that is 133 database questions a second, almost all of them searches. So the
   number of rooms multiplies the database load, not only the number of guests.
2. Why one copy of the app is not enough, and why two are a problem: a list in memory is lost on
   restart, and two copies each with their own list can both accept R7. The data has to live in
   one shared place (PostgreSQL, P07) and the instance has to be stateless.
3. Where a cache helps: the search answer changes only when someone books or cancels, so it can
   be copied (P08). Booking must never read a copy, because the booking rule needs the truth.
