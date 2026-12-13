// P01 illustrative prototype demo. The P01 workshop is code-free; this demo
// only replays the baseline's worked examples against the rules in
// ../baseline/Requirements.md. Fictional people and data only.
//
// Run:  dart run            (from the prototype/ folder)
//       dart run bin/ticket_prototype.dart --data output/bookings.json

import 'dart:io';

import 'package:ticket_prototype/ticket_booking.dart';

const friday = Concert('fri', 'Friday concert', capacity: 20);

Future<void> main(List<String> args) async {
  final dataIndex = args.indexOf('--data');
  final dataFile = File(
    dataIndex >= 0 && dataIndex + 1 < args.length
        ? args[dataIndex + 1]
        : 'output/bookings.json',
  );

  print(
    'P01 ticket-booking prototype (illustrative only; workshop is code-free)',
  );
  print(
    'Rules: ${friday.capacity} unnumbered tickets per concert, '
    'one ticket per customer, no payment.\n',
  );

  // Reference numbers start at B23 so the 20th booking is B42, matching the
  // slides' story. The numbering itself is not a requirement.
  final office = TicketOffice([friday], BookingStore(nextNumber: 23));

  // Start: 19 of 20 tickets already booked by fictional customers.
  for (var i = 1; i <= 19; i++) {
    office.book('Customer ${i.toString().padLeft(2, '0')}', friday.id);
  }
  print(
    '[Start] ${friday.title}: ${office.confirmedCount(friday.id)} of '
    '${friday.capacity} booked',
  );

  // N1: availability is information at this moment, not a promise.
  print(
    '[N1 availability] Alex and Emma both see: '
    '${office.availability(friday.id)} ticket left',
  );

  // Last-ticket story: two overlapping requests for the final ticket.
  print('[N2 last ticket] Alex and Emma click Book; requests overlap...');
  final results = await Future.wait([
    office.bookRequest(
      'Alex',
      friday.id,
      networkDelay: Duration(milliseconds: 5),
    ),
    office.bookRequest(
      'Emma',
      friday.id,
      networkDelay: Duration(milliseconds: 5),
    ),
  ]);
  print('  Alex -> ${results[0]}');
  print('  Emma -> ${results[1]}');
  final count = office.confirmedCount(friday.id);
  print(
    '  Final confirmed count: $count/${friday.capacity} '
    '(R1 capacity holds: ${count <= friday.capacity})',
  );

  // R2: repeated click returns the existing booking.
  final again = office.book('Alex', friday.id);
  print(
    '[R2 repeat click] Alex clicks Book again -> $again; '
    'count still ${office.confirmedCount(friday.id)}',
  );

  // Sold out for anyone else.
  print(
    '[Sold out] Emma tries again -> ${office.book('Emma', friday.id)}; '
    'count still ${office.confirmedCount(friday.id)}',
  );

  // N3 / R3: the saved record is the lasting result. Save, then reopen from
  // the file in a fresh store, as if the app restarted.
  office.store.saveTo(dataFile);
  final reopened = TicketOffice([friday], BookingStore.loadFrom(dataFile));
  print(
    '[N3 check saved result] saved to ${dataFile.path}, reopened in a fresh store',
  );
  print('  Alex opens My bookings -> ${reopened.myBookings('Alex')}');
  print('  Emma opens My bookings -> ${reopened.myBookings('Emma')}');
  print(
    '  Count after reopening: ${reopened.confirmedCount(friday.id)} '
    '(reading created no booking)',
  );

  // Contrast: the slides' broken "stale check" model, labelled Simulated.
  final broken = TicketOffice([friday], BookingStore(nextNumber: 23));
  for (var i = 1; i <= 19; i++) {
    broken.book('Customer $i', friday.id);
  }
  final stale = StaleCheckTicketOffice(broken);
  final brokenResults = await Future.wait([
    stale.book('Alex', friday.id),
    stale.book('Emma', friday.id),
  ]);
  print(
    '\n[Simulated, broken on purpose] stale-check model: '
    'Alex -> ${brokenResults[0]}, Emma -> ${brokenResults[1]}, '
    'saved bookings: ${broken.confirmedCount(friday.id)} for '
    '${friday.capacity} tickets',
  );
}
