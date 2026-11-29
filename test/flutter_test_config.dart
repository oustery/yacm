import 'dart:async';
import 'dart:io';

/// TEMPORARY CI diagnostic: kill a stuck suite instead of waiting for the
/// 6-hour job limit. Removed before merge.
///
/// [testMain] only *registers* the tests and returns immediately, so the
/// watchdog must never be cancelled after it returns.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Timer(const Duration(minutes: 3), () {
    stderr.writeln('YACM-CI watchdog: suite stuck for 3 minutes, exiting');
    exit(1);
  });
  // Backstop for a synchronous block inside the isolate (a Timer cannot fire
  // there): a detached child kills this process no matter what.
  try {
    await Process.start(
      'sh',
      <String>[
        '-c',
        r'sleep 200; kill -9 "$1" 2>/dev/null || true',
        'yacm-watchdog',
        '$pid',
      ],
      mode: ProcessStartMode.detached,
    );
  } catch (e) {
    stderr.writeln('YACM-CI watchdog: cannot start helper ($e)');
  }
  await testMain();
}
