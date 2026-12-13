import 'dart:io';

import 'package:test/test.dart';
import 'package:ticket_prototype/ticket_booking.dart';

const friday = Concert('fri', 'Friday concert', capacity: 20);

TicketOffice officeWith19Booked() {
  final office = TicketOffice([friday], BookingStore());
  for (var i = 1; i <= 19; i++) {
    office.book('Customer $i', friday.id);
  }
  return office;
}

void main() {
  test('A1 last ticket: overlapping Alex/Emma -> one Confirmed, one Sold out, '
      'count 20', () async {
    final office = officeWith19Booked();
    final results = await Future.wait([
      office.bookRequest('Alex', friday.id),
      office.bookRequest('Emma', friday.id),
    ]);
    expect(results.whereType<Confirmed>(), hasLength(1));
    expect(results.whereType<SoldOut>(), hasLength(1));
    expect(office.confirmedCount(friday.id), 20);
  });

  test('A2 sold out: 20/20 booked -> Sold out, no new booking saved', () {
    final office = officeWith19Booked()..book('Alex', friday.id);
    expect(office.book('Emma', friday.id), isA<SoldOut>());
    expect(office.confirmedCount(friday.id), 20);
    expect(office.myBookings('Emma'), isEmpty);
  });

  test('A3 repeat click: second Book returns the same booking', () {
    final office = TicketOffice([friday], BookingStore());
    final first = office.book('Alex', friday.id) as Confirmed;
    final second = office.book('Alex', friday.id);
    expect(second, isA<AlreadyBooked>());
    expect(
      (second as AlreadyBooked).booking.reference,
      first.booking.reference,
    );
    expect(office.myBookings('Alex'), hasLength(1));
  });

  test('A4 saved result survives reopening; checking creates no booking', () {
    final office = TicketOffice([friday], BookingStore());
    final ref = (office.book('Alex', friday.id) as Confirmed).booking.reference;
    final file = File(
      '${Directory.systemTemp.createTempSync('p01').path}/bookings.json',
    );
    office.store.saveTo(file);

    final reopened = TicketOffice([friday], BookingStore.loadFrom(file));
    expect(reopened.myBookings('Alex').single.reference, ref);
    expect(reopened.myBookings('Alex').single.status, 'Confirmed');
    expect(reopened.confirmedCount(friday.id), 1);
  });

  test('capacity is per concert', () {
    const saturday = Concert('sat', 'Saturday concert', capacity: 1);
    final office = TicketOffice([friday, saturday], BookingStore());
    expect(office.book('Alex', 'sat'), isA<Confirmed>());
    expect(office.book('Emma', 'sat'), isA<SoldOut>());
    expect(office.book('Emma', 'fri'), isA<Confirmed>());
  });

  test(
    'simulated broken stale-check model oversells (documents the bug)',
    () async {
      final office = officeWith19Booked();
      final stale = StaleCheckTicketOffice(office);
      await Future.wait([stale.book('Alex', 'fri'), stale.book('Emma', 'fri')]);
      expect(office.confirmedCount('fri'), 21);
    },
  );
}
