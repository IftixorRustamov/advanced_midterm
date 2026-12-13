// lib/api_retry.dart
/// P11 Step 6: retrying without making the problem worse.
///
/// Two rules, and a third that matters more than both.
///
///     backoff   wait longer after each failure - 100 ms, 200, 400 ... up to a 3200 ms ceiling
///     jitter    wait a RANDOM time between 0 and that ceiling, so clients that failed together do
///               not come back together and re-create the overload that caused the failure
///     deadline  stop when the next wait would pass the moment the caller stops waiting
///
/// The deadline is the rule people leave out, and it is the one that stops a retry loop running
/// long after nobody is listening for the answer. It is measured on a clock, so it counts the
/// attempts as well as the waits: an attempt that takes 5 s to fail uses 5 s of a 10 s deadline.
library;

import 'dart:async';
import 'dart:math';

const baseMs = 100;
const ceilingMs = 3200;

final _random = Random();
final _stopwatch = Stopwatch()..start();

// Full jitter: anywhere from 0 to the ceiling, both included.
int anyWaitUpTo(int ceiling) => _random.nextInt(ceiling + 1);

Future<void> pauseFor(int milliseconds) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

// A monotonic clock in milliseconds: unlike DateTime.now(), it never jumps back.
int monotonicNow() => _stopwatch.elapsedMilliseconds;

/// Runs [operation] until it answers without throwing, or until the deadline. The last failure is
/// rethrown: a caller that has run out of budget is told why, not given a silent null.
///
/// [wait] picks the pause for a ceiling, [sleep] takes it and [now] reads the clock in
/// milliseconds; a test passes its own to count them.
///
/// Only what [operation] throws is retried. The operation decides what is worth another try - a
/// timeout, a refused connection, a 503 - and returns everything else, a 400 or a 422 above all,
/// because sending a wrong request again is wrong again, in larger numbers.
Future<T> withBackoff<T>(FutureOr<T> Function() operation, int deadlineMs,
    {int Function(int ceiling) wait = anyWaitUpTo,
    FutureOr<void> Function(int milliseconds) sleep = pauseFor,
    int Function() now = monotonicNow,
    void Function(Object failure, int pause)? onRetry}) async {
  final start = now();
  var ceiling = baseMs;
  while (true) {
    try {
      return await operation();
    } catch (failure) {
      final pause = wait(ceiling);
      // Ask BEFORE waiting: a wait that ends past the deadline is time spent on an answer nobody
      // will read. The clock has also run during the attempt itself.
      if (now() - start + pause > deadlineMs) rethrow;
      onRetry?.call(failure, pause);
      await sleep(pause);
      // Doubled up to the ceiling rather than computed as a power of two, which would overflow
      // an int after enough attempts with short random waits.
      ceiling = min(ceiling * 2, ceilingMs);
    }
  }
}

/// A failure worth another attempt that is not an exception of its own: the server answered,
/// but with 503 (overloaded) - the one status that says "the same request may succeed later".
class RetryableStatus implements Exception {
  RetryableStatus(this.statusCode, this.body);

  final int statusCode;
  final String body;

  @override
  String toString() => 'RetryableStatus: $statusCode $body';
}
