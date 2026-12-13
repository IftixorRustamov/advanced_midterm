import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import '../bin/child.dart' as child;

void main() {
  test('bounded calculation is deterministic user-mode arithmetic', () {
    expect(child.sumOfSquares(10), 385);
    expect(child.sumOfSquares(child.calculationN), 333333833333500000);
  });

  test(
    'default demonstration exit code is 7 (restore it after the experiment)',
    () {
      expect(child.EXIT_CODE, 7);
    },
  );

  test(
    'parent starts child, child blocks until Enter, parent reports exit code 7',
    () async {
      final outDir = Directory.systemTemp.createTempSync('p02');
      final parent = await Process.start(
        Platform.resolvedExecutable,
        ['bin/parent.dart'],
        environment: {'P02_OUTPUT_DIR': outDir.path},
      );
      final lines = <String>[];
      final prompt = Completer<void>();
      parent.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            lines.add(line);
            if (line.contains('waiting for Enter') && !prompt.isCompleted) {
              prompt.complete();
            }
          });
      parent.stderr.drain<void>();

      await prompt.future.timeout(const Duration(seconds: 30));
      // Blocked: with no input the child (and so the parent) must not finish.
      final early = await parent.exitCode
          .then<int?>((c) => c)
          .timeout(const Duration(seconds: 1), onTimeout: () => null);
      expect(
        early,
        isNull,
        reason: 'child should be blocked waiting for Enter',
      );

      parent.stdin.writeln();
      await parent.stdin.close();
      expect(await parent.exitCode, 0);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(lines, contains('Child exit code: 7'));
      final childPid = RegExp(
        r'child pid=(\d+)',
      ).firstMatch(lines.join('\n'))!.group(1);
      final saved = File('${outDir.path}/child-result.txt').readAsStringSync();
      expect(saved, contains('child_pid=$childPid'));
      expect(saved, contains('requested_exit_code=7'));
      outDir.deleteSync(recursive: true);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  test(
    'explicit fork/exec/wait: exec keeps the PID, waitpid reports 7',
    () async {
      final r = await Process.run(Platform.resolvedExecutable, [
        'bin/fork_exec_wait.dart',
      ]);
      final out = r.stdout as String;
      final forked = RegExp(
        r'\[parent \d+\] fork\(\) returned (\d+)',
      ).firstMatch(out)!.group(1);
      final execd = RegExp(
        r'after exec\].*: pid=(\d+)',
      ).firstMatch(out)!.group(1);
      expect(execd, forked);
      expect(out, contains('exit status=7'));
    },
    testOn: 'mac-os || linux',
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
