# Diagnostic — start with what you already know

My starting point (Iftixor Rustamov), not a graded test.

| Field | Answer |
|---|---|
| **Programming** | I can write a function like `availability(concertId)` that returns how many tickets are left for one concert (capacity minus confirmed bookings). I wrote it in Dart for the prototype (`TicketOffice.availability`). |
| **SQL** | Not sure of the exact syntax yet. I would ask the stored bookings for the rows where the customer is Alex and the concert is Friday, and look at the status and reference. I need practice with `WHERE` and joins — and I don't have `psql` installed yet (see Tool-access.md). |
| **Computer** | Whatever a program only holds in working memory (RAM) is gone when it closes or crashes; only what it saved (a file, a database) can be found later. |
| **Learning goal** | For P02: how do I see the process my program started (its ID and state) while it runs? Later: how do two overlapping requests avoid both taking the last ticket? |

One thing I can explain: the capacity check. One question I have: how to find a saved booking with SQL.
