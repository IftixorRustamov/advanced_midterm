// P02 lab child — Dart port of the course's child.py.
//
// What it does, in order (see Worksheet.md for the state explanation):
//   1. prints its identity (PID, PPID, platform)            -> running
//   2. does a short bounded calculation in user mode         -> running
//      (optionally keeps calculating for --busy-seconds N so `ps` can catch
//       it in state R; the original lab's calculation is too short to sample)
//   3. asks you to press Enter and blocks reading stdin      -> blocked
//   4. writes synthetic lab values to output/child-result.txt (OS file service)
//   5. exits with EXIT_CODE; the parent's wait reports it    -> terminated
//
// Started by bin/parent.dart. Can also be run alone: dart bin/child.dart
// Typed input is read and discarded; it is NOT stored in the output file.

import 'dart:ffi';
import 'dart:io';

/// The one value the change experiment edits: change 7 to 0, save, rerun
/// parent.dart, record the result, then restore 7.
// ignore: constant_identifier_names
const int EXIT_CODE = 7;

/// Upper bound of the bounded demo calculation (sum of squares 1..N).
const int calculationN = 1000000;

void main(List<String> args) {
  final busySeconds = _intArg(args, '--busy-seconds') ?? 0;
  final ppid = parentPid();

  _say(
    'started: pid=$pid ppid=${ppid ?? 'unavailable'} '
    'platform=${Platform.operatingSystem} dart=${Platform.version.split(' ').first}',
  );

  // User-mode work: arithmetic on values already in this process's memory.
  // No system call is needed for the calculation itself.
  final sw = Stopwatch()..start();
  var result = sumOfSquares(calculationN);
  var rounds = 1;
  while (sw.elapsed < Duration(seconds: busySeconds)) {
    result = sumOfSquares(calculationN);
    rounds++;
  }
  _say(
    'calculation done: sum_of_squares(1..$calculationN)=$result '
    '(rounds=$rounds, ${sw.elapsedMilliseconds} ms)',
  );

  // Blocking read: the read() system call has no data until Enter arrives,
  // so the kernel blocks this execution. Inspect the process now.
  _say(
    'waiting for Enter -> blocked on stdin. Inspect me from another terminal:',
  );
  _say('  ps -o pid,ppid,stat,time,rss,vsz,comm -p $pid');
  stdin.readLineSync(); // typed text is discarded on purpose

  final out = outputFile();
  out.parent.createSync(recursive: true);
  out.writeAsStringSync(
    labValues(
      childPid: pid,
      parentPid: ppid,
      result: result,
      busySeconds: busySeconds,
    ),
  );
  _say('wrote ${out.path}; exiting with code $EXIT_CODE');
  exit(EXIT_CODE);
}

/// Bounded, deterministic user-mode calculation.
int sumOfSquares(int n) {
  var total = 0;
  for (var i = 1; i <= n; i++) {
    total += i * i;
  }
  return total;
}

/// Synthetic lab values: identity and platform of this run. Not a booking,
/// not real enrollment data.
String labValues({
  required int childPid,
  required int? parentPid,
  required int result,
  required int busySeconds,
}) => [
  '# P02 synthetic lab values (Dart port). Not a booking; typed input is not stored.',
  'run_at=${DateTime.now().toIso8601String()}',
  'child_pid=$childPid',
  'parent_pid=${parentPid ?? 'unavailable'}',
  'platform=${Platform.operatingSystem}',
  'os_version=${Platform.operatingSystemVersion}',
  'cpu_count=${Platform.numberOfProcessors}',
  'runtime=dart ${Platform.version.split(' ').first}',
  'executable=${Platform.resolvedExecutable}',
  'calculation=sum_of_squares(1..$calculationN)',
  'calculation_result=$result',
  'busy_seconds=$busySeconds',
  'requested_exit_code=$EXIT_CODE',
  '',
].join('\n');

/// Lab folder's output/child-result.txt (override with P02_OUTPUT_DIR, used
/// by the tests so they do not overwrite your evidence file).
File outputFile() {
  final dir =
      Platform.environment['P02_OUTPUT_DIR'] ??
      File.fromUri(
        Platform.script,
      ).parent.parent.uri.resolve('output').toFilePath();
  return File('$dir${Platform.pathSeparator}child-result.txt');
}

/// dart:io has no PPID API, so ask libc's getppid() through FFI (POSIX).
/// Returns null where unavailable (e.g. Windows) instead of inventing one.
int? parentPid() {
  if (Platform.isWindows) return null;
  try {
    final getppid = DynamicLibrary.process()
        .lookupFunction<Int32 Function(), int Function()>('getppid');
    return getppid();
  } catch (_) {
    return null;
  }
}

int? _intArg(List<String> args, String name) {
  final i = args.indexOf(name);
  return i >= 0 && i + 1 < args.length ? int.tryParse(args[i + 1]) : null;
}

void _say(String message) {
  final t = DateTime.now().toIso8601String().substring(11, 23);
  stdout.writeln('[child  $pid $t] $message');
}
