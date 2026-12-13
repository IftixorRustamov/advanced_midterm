// tool/compare_repairs.dart
// P09 repairs: the real concurrent test of every repair, over HTTP, against PostgreSQL.
//
// For each repair (HOTEL_REPAIR, see lib/reservations/src/postgres_store.dart) it
//   1. prepares the database for that repair alone: an empty reservations table, the id sequence at
//      101, the guard table at version 0, and the exclusion constraint OFF - except for
//      "constraint", where it is ON;
//   2. starts two instances of the app, on 8009 and 8010, with HOTEL_SLOW_STEP=1 and HOTEL_TRACE=1;
//   3. runs tool/race_http.dart's race twice: both bookings to one instance, then Maya to 8009 and
//      Omar to 8010 - and counts the Confirmed rows for R7 12-14 Nov in PostgreSQL itself;
//   4. with --pairs N (S2 in docs/quality-scenarios.md): restarts both instances without the slow
//      step and sends N pairs of identical bookings at the same moment, each pair for its own night
//      of R7, one request of each pair to each instance - and counts nights with more than one
//      Confirmed reservation.
// At the end it puts the database back the way P09 leaves it: constraint on, no guard table, and
// an empty reservations table. It EMPTIES the reservations table: use it on your laptop's database.
//
//   docker compose up -d
//   dart run tool/compare_repairs.dart              the two races for every repair
//   dart run tool/compare_repairs.dart --pairs 100  ... and S2's 100 simultaneous pairs as well
//   dart run tool/compare_repairs.dart optimistic   only the repairs named
//
// It exits with 1 if any repair did not give the result it is expected to give.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';

const repairs = ['none', 'in-process-lock', 'for-update', 'optimistic', 'serializable', 'constraint'];
const ports = [8009, 8010];
const binary = '.dart_tool/compare_repairs/hotel';

const constraintSql = 'ALTER TABLE reservations ADD CONSTRAINT reservations_no_overlap '
    "EXCLUDE USING gist (room WITH =, daterange(check_in, check_out, '[)') WITH &&) "
    "WHERE (status = 'Confirmed')";

// How many Confirmed reservations of R7 each repair should leave, with one instance and with two.
// Only "none" double-books everywhere; the in-process lock only inside one process.
const expected = {
  'none': (one: 2, two: 2),
  'in-process-lock': (one: 1, two: 2),
  'for-update': (one: 1, two: 1),
  'optimistic': (one: 1, two: 1),
  'serializable': (one: 1, two: 1),
  'constraint': (one: 1, two: 1),
};

late Connection db;

Future<void> main(List<String> args) async {
  final pairsAt = args.indexOf('--pairs');
  final pairs = pairsAt >= 0 ? int.parse(args[pairsAt + 1]) : 0;
  final chosen = args.where(repairs.contains).toList();
  db = await Connection.open(
      Endpoint(
          host: 'localhost',
          port: int.parse(Platform.environment['HOTEL_DB_PORT'] ?? '5439'),
          database: 'hotel',
          username: 'hotel',
          password: 'hotel'),
      settings: ConnectionSettings(sslMode: SslMode.disable));

  print('Compiling bin/main.dart once, so each instance starts in milliseconds...');
  Directory('.dart_tool/compare_repairs').createSync(recursive: true);
  final compile = await Process.run('dart', ['compile', 'exe', 'bin/main.dart', '-o', binary]);
  if (compile.exitCode != 0) {
    stderr.writeln(compile.stderr);
    exit(1);
  }

  final rows = <List<String>>[];
  var failures = 0;
  try {
    for (final repair in chosen.isEmpty ? repairs : chosen) {
      print('');
      print('=== HOTEL_REPAIR=$repair');
      await prepare(repair);
      final apps = await startBoth(repair, slow: true);
      final one = await race(ports[0], ports[0]);
      await reset();
      final two = await race(ports[0], ports[1]);
      final logs = await stopAll(apps);

      String? stress;
      if (pairs > 0) {
        await reset();
        final fast = await startBoth(repair, slow: false);
        stress = await pairsAtOnce(pairs);
        final fastLog = await stopAll(fast);
        final gaveUp = fastLog.where((line) => line.startsWith('Bad state: Gave up')).length;
        final serialization = fastLog.where((line) => line.contains('40001')).length;
        if (gaveUp > 0) stress = '$stress; 500s: optimistic gave up after 3 attempts ($gaveUp)';
        if (serialization > 0 && repair == 'serializable') {
          stress = '$stress; 500s: still 40001 after 3 attempts';
        }
      }

      final want = expected[repair]!;
      final ok = one.confirmed == want.one && two.confirmed == want.two;
      if (!ok) failures++;
      rows.add([
        repair,
        '${one.answers} -> ${one.confirmed}',
        '${two.answers} -> ${two.confirmed}',
        if (pairs > 0) stress!,
        cost(repair, logs),
        ok ? 'as expected' : 'UNEXPECTED',
      ]);
    }
  } finally {
    await restore();
    await db.close();
  }

  print('');
  print('Two bookings for R7 12-14 Nov, Maya first and Omar 500 ms later, HOTEL_SLOW_STEP=1.');
  print('"-> n" is the number of Confirmed rows for R7 12-14 Nov that PostgreSQL holds afterwards.');
  print('');
  final header = [
    'HOTEL_REPAIR',
    'one instance (8009)',
    'two instances (8009 + 8010)',
    if (pairs > 0) '$pairs pairs, two instances',
    'measured cost (from HOTEL_TRACE)',
    'result',
  ];
  print('| ${header.join(' | ')} |');
  print('|${header.map((_) => '---').join('|')}|');
  for (final row in rows) {
    print('| ${row.join(' | ')} |');
  }
  print('');
  print(failures == 0
      ? 'Every repair gave the result it is expected to give.'
      : '$failures repair(s) did NOT give the expected result.');
  exit(failures == 0 ? 0 : 1);
}

// ------------------------------------------------------------------------- the database

Future<void> reset() async {
  await db.execute('TRUNCATE reservations');
  await db.execute("SELECT setval('reservation_ids', 101, false)");
  await db.execute("UPDATE room_booking_guard SET version = 0");
}

Future<void> prepare(String repair) async {
  await db.execute('CREATE TABLE IF NOT EXISTS room_booking_guard '
      '(room text PRIMARY KEY, version integer NOT NULL DEFAULT 0)');
  await db.execute("INSERT INTO room_booking_guard (room) VALUES ('R7'), ('R8') "
      'ON CONFLICT (room) DO NOTHING');
  await reset();
  await db.execute('ALTER TABLE reservations DROP CONSTRAINT IF EXISTS reservations_no_overlap');
  if (repair == 'constraint') await db.execute(constraintSql);
}

Future<void> restore() async {
  await db.execute('TRUNCATE reservations');
  await db.execute("SELECT setval('reservation_ids', 101, false)");
  await db.execute('ALTER TABLE reservations DROP CONSTRAINT IF EXISTS reservations_no_overlap');
  await db.execute(constraintSql);
  await db.execute('DROP TABLE IF EXISTS room_booking_guard');
  print('');
  print('Database put back as P09 leaves it: constraint on, no guard table, no reservations.');
}

Future<int> confirmed(String checkIn, String checkOut) async => (await db.execute(
        Sql.named("SELECT count(*) FROM reservations WHERE room = 'R7' AND status = 'Confirmed' "
            'AND check_in < @out:date AND @in:date < check_out'),
        parameters: {'in': DateTime.parse('${checkIn}T00:00:00Z'), 'out': DateTime.parse('${checkOut}T00:00:00Z')}))
    .first
    .first as int;

// ------------------------------------------------------------------------- the app

typedef App = ({Process process, List<String> log});

Future<List<App>> startBoth(String repair, {required bool slow}) async => [
      for (final port in ports) await start(repair, port, slow: slow),
    ];

Future<App> start(String repair, int port, {required bool slow}) async {
  final process = await Process.start(binary, [], environment: {
    'HOTEL_REPAIR': repair,
    'HOTEL_PORT': '$port',
    'HOTEL_SLOW_STEP': slow ? '1' : '0',
    'HOTEL_TRACE': '1',
  });
  final log = <String>[];
  final listening = Completer<void>();
  process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
    log.add(line);
    if (line.startsWith('Listening') && !listening.isCompleted) listening.complete();
  });
  // A request that fails (500) makes shelf print a stack trace; keep it in the log, not on screen.
  process.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen(log.add);
  await listening.future.timeout(const Duration(seconds: 20));
  print('  ${log.first}');
  return (process: process, log: log);
}

Future<List<String>> stopAll(List<App> apps) async {
  for (final app in apps) {
    app.process.kill();
    await app.process.exitCode;
  }
  return [for (final app in apps) ...app.log];
}

// ------------------------------------------------------------------------- the races

final client = HttpClient()..maxConnectionsPerHost = 400;

Future<int> book(int port, String name, String checkIn, String checkOut) async {
  final request = await client.postUrl(Uri.parse('http://localhost:$port/reservations'));
  request.headers.contentType = ContentType.json;
  request.write(jsonEncode({
    'guestName': name,
    'guestEmail': '${name.toLowerCase()}@example.com',
    'room': 'R7',
    'checkIn': checkIn,
    'checkOut': checkOut,
  }));
  final response = await request.close();
  await response.drain<void>();
  return response.statusCode;
}

// tool/race_http.dart's race: a warm-up, then Maya, then Omar 500 ms later.
Future<({String answers, int confirmed})> race(int mayaPort, int omarPort) async {
  for (final port in {mayaPort, omarPort}) {
    await (await (await client.getUrl(Uri.parse('http://localhost:$port/stats'))).close())
        .drain<void>();
  }
  final answers = await Future.wait([
    book(mayaPort, 'Maya', '2026-11-12', '2026-11-14'),
    Future<void>.delayed(const Duration(milliseconds: 500))
        .then((_) => book(omarPort, 'Omar', '2026-11-12', '2026-11-14')),
  ]);
  final count = await confirmed('2026-11-12', '2026-11-14');
  print('  Maya -> $mayaPort, Omar -> $omarPort: ${answers.join(' / ')}, confirmed: $count');
  return (answers: answers.join('/'), confirmed: count);
}

// S2: n pairs, each pair two identical bookings for one night of R7 sent at the same moment, one to
// each instance; all pairs at once. Nights from 1 Jan 2027 on, so no two pairs share a night.
Future<String> pairsAtOnce(int n) async {
  String day(int offset) =>
      DateTime.utc(2027, 1, 1).add(Duration(days: offset)).toIso8601String().substring(0, 10);
  final watch = Stopwatch()..start();
  final statuses = await Future.wait([
    for (var i = 0; i < n; i++) ...[
      book(ports[0], 'Maya', day(i), day(i + 1)),
      book(ports[1], 'Omar', day(i), day(i + 1)),
    ],
  ]);
  final seconds = watch.elapsedMilliseconds / 1000;
  final doubled = (await db.execute("SELECT count(*) FROM (SELECT check_in FROM reservations "
          "WHERE room = 'R7' AND status = 'Confirmed' GROUP BY check_in HAVING count(*) > 1) AS d"))
      .first
      .first as int;
  final created = statuses.where((status) => status == 201).length;
  final refused = statuses.where((status) => status == 409).length;
  final failed = statuses.where((status) => status == 500).length;
  final summary = '$created x 201, $refused x 409${failed > 0 ? ', $failed x 500' : ''}, '
      '$doubled double-booked night(s), ${seconds.toStringAsFixed(2)} s';
  print('  $n pairs at once: $summary');
  return summary;
}

// ------------------------------------------------------------------------- what it cost

String cost(String repair, List<String> log) {
  int? ms(String line, RegExp pattern) => int.tryParse(pattern.firstMatch(line)?.group(1) ?? '');
  final waits = [
    for (final line in log)
      ms(line, RegExp(r'(?:FOR UPDATE on R7 returned|in-process lock on R7 taken) after (\d+) ms')),
  ].whereType<int>().toList();
  final retries = log.where((line) => line.contains('ROLLBACK')).length;
  final refusals = log.where((line) => line.contains('refused: 23P01')).length;
  switch (repair) {
    case 'none':
      return 'nothing: and nothing stops it';
    case 'in-process-lock':
    case 'for-update':
      final longest = waits.isEmpty ? 0 : waits.reduce((a, b) => a > b ? a : b);
      return 'Omar waited for the lock, longest: $longest ms';
    case 'optimistic':
      return 'no lock waited for; $retries rollback + redo in the 2 races';
    case 'serializable':
      return '$retries x 40001 rolled back and retried in the 2 races';
    default:
      return '$refusals INSERT(s) refused with 23P01 -> 409 in the 2 races';
  }
}
