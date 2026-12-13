# Glossary — five business terms (one meaning everywhere)

| Term | Agreed meaning in this baseline | Where it is used |
|---|---|---|
| **Capacity** | The maximum number of confirmed bookings for **one** concert (Friday: 20). | R1, N2, A1 |
| **Concert** | The event/date customers request. Capacity belongs to the concert, not to the whole app. | everywhere |
| **Confirmed booking** | A **saved** record giving one customer entry to one concert (customer, concert, reference, status). It does **not** mean an email was delivered. | N2, N3, R3, Q3 |
| **Sold out** | Confirmed bookings have reached capacity, so the app **saves no new booking** and says so. | A1, A2, sold-out requirement |
| **Cancellation** | Releasing a booking — **unresolved**: only under a policy Claire has not yet agreed (Scope.md P-2). We do not define a rule for it. | Scope.md |

Supporting words (not part of the five, used to keep wording consistent):

- **Booking reference** — the identifier shown to the customer, e.g. B42.
- **Email pending** — delivery status of the confirmation email; independent of the booking status.
- **Request** — a message asking the app to do something (a click on Book sends one). A request is not a booking.

Consistency check: "Confirmed" means saved in Requirements.md, Worked-example.md, Context.md and the
prototype (`Booking.status`). If any file used "confirmed = email sent", we would change that file.
