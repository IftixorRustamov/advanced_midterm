// tool/two_sessions.dart
// P09 Steps 5 and 6 without typing into two psql windows: two real PostgreSQL sessions, Maya's and
// Omar's, run exactly the statements of the slides' "Terminal A" and "Terminal B", and every line
// is printed with the time it happened, so the wait (Step 5) or the redo (Step 6) is measured.
//
//   dart run tool/two_sessions.dart for-update    Step 5: SELECT ... FOR UPDATE on the guard row
//   dart run tool/two_sessions.dart optimistic    Step 6: optimistic version checking
//
// It needs PostgreSQL from docker-compose.yml (localhost:5439, HOTEL_DB_PORT overrides it). Like the
// slides' "reset" step it starts from an empty reservations table and a guard row at version 0:
// it creates room_booking_guard if it is missing and EMPTIES the reservations table first.
// Maya holds her transaction open for one second, as terminal A does on the slides.
import 'dart:io';

import 'package:postgres/postgres.dart';

final watch = Stopwatch();

void say(String who, String what) =>
    print('${(watch.elapsedMilliseconds / 1000).toStringAsFixed(2).padLeft(5)}s  ${who.padRight(5)}  $what');

const overlap = "SELECT count(*) FROM reservations WHERE room = 'R7' AND status = 'Confirmed' "
    "AND check_in < '2026-11-14' AND '2026-11-12' < check_out";

String insert(String id, String name) =>
    "INSERT INTO reservations (id, guest_name, guest_email, room, check_in, check_out, status) "
    "VALUES ('$id', '$name', '${name.toLowerCase()}@example.com', 'R7', '2026-11-12', '2026-11-14', 'Confirmed')";

Future<Connection> open() => Connection.open(
    Endpoint(
        host: 'localhost',
        port: int.parse(Platform.environment['HOTEL_DB_PORT'] ?? '5439'),
        database: 'hotel',
        username: 'hotel',
        password: 'hotel'),
    settings: ConnectionSettings(sslMode: SslMode.disable));

Future<int> number(Connection session, String sql) async =>
    (await session.execute(sql)).first.first as int;

Future<void> main(List<String> args) async {
  final mode = args.isEmpty ? 'for-update' : args.first;
  if (mode != 'for-update' && mode != 'optimistic') {
    stderr.writeln('usage: dart run tool/two_sessions.dart for-update|optimistic');
    exit(2);
  }
  final setup = await open();
  await setup.execute('CREATE TABLE IF NOT EXISTS room_booking_guard '
      '(room text PRIMARY KEY, version integer NOT NULL DEFAULT 0)');
  await setup.execute("INSERT INTO room_booking_guard (room) VALUES ('R7'), ('R8') "
      'ON CONFLICT (room) DO NOTHING');
  await setup.execute('UPDATE room_booking_guard SET version = 0');
  await setup.execute('TRUNCATE reservations');

  final mayaSession = await open();
  final omarSession = await open();
  watch.start();
  if (mode == 'for-update') {
    await forUpdate(mayaSession, omarSession);
  } else {
    await optimistic(mayaSession, omarSession);
  }
  print('');
  print('Confirmed reservations for R7: ${await number(setup, overlap)}');
  for (final session in [mayaSession, omarSession, setup]) {
    await session.close();
  }
}

Future<void> forUpdate(Connection mayaSession, Connection omarSession) async {
  Future<void> maya() async {
    await mayaSession.execute('BEGIN');
    say('Maya', 'BEGIN');
    await mayaSession.execute("SELECT version FROM room_booking_guard WHERE room = 'R7' FOR UPDATE");
    say('Maya', 'SELECT ... FOR UPDATE returned, so Maya holds the lock on R7');
    say('Maya', 'overlap check sees ${await number(mayaSession, overlap)}');
    await Future<void>.delayed(const Duration(seconds: 1)); // terminal A keeps its transaction open
    await mayaSession.execute(insert('R101', 'Maya'));
    say('Maya', 'INSERT R101');
    await mayaSession.execute('COMMIT');
    say('Maya', 'COMMIT, which releases the lock');
  }

  late double waited;
  Future<void> omar() async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await omarSession.execute('BEGIN');
    say('Omar', 'BEGIN');
    say('Omar', 'SELECT ... FOR UPDATE  ... waiting ...');
    final started = watch.elapsedMilliseconds;
    await omarSession.execute("SELECT version FROM room_booking_guard WHERE room = 'R7' FOR UPDATE");
    waited = (watch.elapsedMilliseconds - started) / 1000;
    say('Omar', '... the wait ends, Omar now holds the lock');
    final seen = await number(omarSession, overlap);
    say('Omar', 'overlap check sees $seen');
    if (seen == 0) {
      await omarSession.execute(insert('R102', 'Omar'));
      say('Omar', 'INSERT R102');
    } else {
      say('Omar', 'refuses: Unavailable');
    }
    await omarSession.execute('COMMIT');
  }

  await Future.wait([maya(), omar()]);
  print('');
  print('Omar waited ${waited.toStringAsFixed(2)} seconds for a room he was never going to get.');
}

Future<void> optimistic(Connection mayaSession, Connection omarSession) async {
  var redone = 0;
  Future<void> maya() async {
    for (var attempt = 1; attempt <= 3; attempt++) {
      await mayaSession.execute('BEGIN');
      say('Maya', 'BEGIN');
      final version = await number(mayaSession, "SELECT version FROM room_booking_guard WHERE room = 'R7'");
      say('Maya', 'reads version = $version   (a plain SELECT: no lock, no wait)');
      final seen = await number(mayaSession, overlap);
      say('Maya', 'overlap check sees $seen');
      if (seen > 0) {
        say('Maya', 'refuses: Unavailable');
        await mayaSession.execute('COMMIT');
        return;
      }
      if (attempt == 1) await Future<void>.delayed(const Duration(seconds: 1)); // terminal A pauses
      final claim = await mayaSession.execute(
          'UPDATE room_booking_guard SET version = version + 1 '
          "WHERE room = 'R7' AND version = $version");
      if (claim.affectedRows == 0) {
        say('Maya', 'UPDATE ... WHERE version = $version matched 0 rows, so somebody else booked first');
        await mayaSession.execute('ROLLBACK');
        say('Maya', 'ROLLBACK, then try again');
        redone++;
        continue;
      }
      say('Maya', 'UPDATE ... WHERE version = $version matched 1 row, so Maya owns the claim');
      await mayaSession.execute(insert('R101', 'Maya'));
      say('Maya', 'INSERT R101');
      await mayaSession.execute('COMMIT');
      say('Maya', 'COMMIT');
      return;
    }
  }

  Future<void> omar() async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await omarSession.execute('BEGIN');
    say('Omar', 'BEGIN');
    final version = await number(omarSession, "SELECT version FROM room_booking_guard WHERE room = 'R7'");
    say('Omar', 'reads version = $version   (the same $version; Omar did not wait either)');
    say('Omar', 'overlap check sees ${await number(omarSession, overlap)}');
    final claim = await omarSession.execute(
        "UPDATE room_booking_guard SET version = version + 1 WHERE room = 'R7' AND version = $version");
    say('Omar', 'UPDATE ... WHERE version = $version matched ${claim.affectedRows} row, so Omar owns the claim');
    await omarSession.execute(insert('R102', 'Omar'));
    say('Omar', 'INSERT R102');
    await omarSession.execute('COMMIT');
    say('Omar', 'COMMIT');
  }

  await Future.wait([maya(), omar()]);
  print('');
  print('Nobody waited for a lock. The request that lost did its work ${redone + 1} times.');
}
