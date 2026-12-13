/// P01 illustrative prototype of the ticket-booking baseline.
///
/// The P01 workshop itself is code-free. This file only exists so the
/// baseline rules in ../baseline/Requirements.md can be run and checked:
///
/// * N1 availability, N2 book, N3 check a saved booking (functional needs)
/// * R1 capacity: confirmed bookings never exceed a concert's capacity
/// * R2 duplicates: one customer has at most one confirmed booking per concert
/// * R3 meaning: "Confirmed" means a saved [Booking], not a message
///
/// Out of scope on purpose (see Scope.md): payment, cancellation, waiting
/// list, numbered seats, several tickets per customer, email.
library;

import 'dart:convert';
import 'dart:io';

/// A concert (event/date) that customers request. Capacity belongs to the
/// concert, not to the whole app.
class Concert {
  const Concert(this.id, this.title, {this.capacity = 20});

  final String id;
  final String title;
  final int capacity;
}

/// A saved record giving one customer entry to one concert (R3).
class Booking {
  const Booking(this.reference, this.customer, this.concertId);

  final String reference;
  final String customer;
  final String concertId;
  String get status => 'Confirmed';

  Map<String, Object> toJson() => {
    'reference': reference,
    'customer': customer,
    'concertId': concertId,
    'status': status,
  };

  factory Booking.fromJson(Map<String, dynamic> json) => Booking(
    json['reference'] as String,
    json['customer'] as String,
    json['concertId'] as String,
  );

  @override
  String toString() => '$reference $status for $concertId ($customer)';
}

/// The three answers the Book action can give.
sealed class BookResult {
  const BookResult();
}

/// A new booking was saved for this request.
class Confirmed extends BookResult {
  const Confirmed(this.booking);
  final Booking booking;
  @override
  String toString() => 'Confirmed ${booking.reference}';
}

/// Capacity already reached; nothing was saved.
class SoldOut extends BookResult {
  const SoldOut();
  @override
  String toString() => 'Sold out (no booking saved)';
}

/// The customer already holds a booking for this concert; the existing one
/// is returned and nothing new is saved.
class AlreadyBooked extends BookResult {
  const AlreadyBooked(this.booking);
  final Booking booking;
  @override
  String toString() =>
      'Already booked ${booking.reference} (no new booking saved)';
}

/// Storage: remembers bookings so they can be found again (the lasting
/// result). Kept deliberately tiny: a list plus an optional JSON file.
class BookingStore {
  BookingStore({int nextNumber = 1}) : _nextNumber = nextNumber;

  final List<Booking> _bookings = [];
  int _nextNumber;

  List<Booking> get all => List.unmodifiable(_bookings);

  Booking add(String customer, String concertId) {
    final booking = Booking('B${_nextNumber++}', customer, concertId);
    _bookings.add(booking);
    return booking;
  }

  void saveTo(File file) {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'nextNumber': _nextNumber,
        'bookings': [for (final b in _bookings) b.toJson()],
      }),
    );
  }

  static BookingStore loadFrom(File file) {
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final store = BookingStore(nextNumber: json['nextNumber'] as int);
    for (final b in json['bookings'] as List) {
      store._bookings.add(Booking.fromJson(b as Map<String, dynamic>));
    }
    return store;
  }
}

/// Booking: decides whether a request can be confirmed.
class TicketOffice {
  TicketOffice(List<Concert> concerts, this.store)
    : _concerts = {for (final c in concerts) c.id: c};

  final Map<String, Concert> _concerts;
  final BookingStore store;

  Concert concert(String id) =>
      _concerts[id] ?? (throw ArgumentError('Unknown concert $id'));

  int confirmedCount(String concertId) =>
      store.all.where((b) => b.concertId == concertId).length;

  /// N1: stated availability right now. Information, not a promise that a
  /// later request will succeed.
  int availability(String concertId) =>
      concert(concertId).capacity - confirmedCount(concertId);

  /// N2: request one ticket.
  ///
  /// Check and save happen in one synchronous step (no `await` in between),
  /// so in a single Dart isolate two overlapping requests cannot both pass
  /// the capacity check. That is the "coordinated" model from the slides; a
  /// real multi-process server needs a database mechanism instead (P11).
  BookResult book(String customer, String concertId) {
    final existing = _find(customer, concertId);
    if (existing != null) return AlreadyBooked(existing); // R2
    if (availability(concertId) <= 0) return const SoldOut(); // R1
    return Confirmed(store.add(customer, concertId)); // R3: saved = confirmed
  }

  /// The same Book action arriving as an asynchronous request, e.g. after a
  /// network delay. Several of these can be in flight at once (overlap).
  Future<BookResult> bookRequest(
    String customer,
    String concertId, {
    Duration networkDelay = Duration.zero,
  }) async {
    await Future<void>.delayed(networkDelay);
    return book(customer, concertId);
  }

  /// N3: My bookings. Read-only: creates no booking.
  List<Booking> myBookings(String customer) =>
      store.all.where((b) => b.customer == customer).toList();

  Booking? _find(String customer, String concertId) {
    for (final b in store.all) {
      if (b.customer == customer && b.concertId == concertId) return b;
    }
    return null;
  }
}

/// BROKEN ON PURPOSE: the slides' "an earlier check can become out of date"
/// classroom model. It reads the count, lets other work run (`await`), then
/// saves using the old answer. Used only to show the 21-bookings result as
/// a labelled simulation. Never use this design.
class StaleCheckTicketOffice {
  StaleCheckTicketOffice(this.office);
  final TicketOffice office;

  Future<String> book(String customer, String concertId) async {
    final seenAvailable = office.availability(concertId); // earlier check
    await Future<void>.delayed(Duration.zero); // the other request runs here
    if (seenAvailable <= 0) return 'Sold out';
    office.store.add(customer, concertId); // saves using the stale check
    return 'Confirmed';
  }
}
