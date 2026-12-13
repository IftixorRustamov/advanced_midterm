# Decision 001 — Start with one app containing Booking, Storage and Notification modules

| | |
|---|---|
| **Status** | provisional (P01) |
| **Problem** | A small fictional team must build the first version, and still be able to explain who decides a booking and who only reports it (e.g. when email fails). |
| **Options** | (a) one application with three modules; (b) separate services for booking, storage and email; (c) "twenty services because there are twenty tickets" — rejected, no need behind it |
| **Choice** | (a) One application. **Booking** decides confirm / sold out / already booked; **Storage** remembers bookings; **Notification** tries to deliver email about a saved booking. |
| **Benefit** | One thing to run and release; the three jobs are still clear, so a failed email cannot cancel or create a ticket. |
| **Cost** | Modules are released together — a change to email ships with the booking code. |
| **Reconsider when** | We need to update email independently of booking, or evidence shows one part needs to scale or fail separately. Then compare running email separately **with the extra communication, recovery and operating work it creates**. |

"We chose separate services because they are modern" would be missing the problem, the other options
and the extra work it creates.
