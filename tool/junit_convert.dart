import 'dart:convert';
import 'dart:io';

/// Converts `flutter test --machine` output into a JUnit XML report.
/// Usage: dart run tool/junit_convert.dart <machine-log> <output.xml>
Future<void> main(List<String> arguments) async {
  final inputPath = arguments.isNotEmpty ? arguments[0] : 'flutter-test.log';
  final outputPath =
      arguments.length > 1 ? arguments[1] : 'test-results/junit.xml';
  final lines = File(inputPath).readAsLinesSync();
  final names = <int, String>{};
  final durations = <int, int>{};
  final results = <int, String>{};
  var totalTimeMs = 0;
  for (final line in lines) {
    if (line.trim().isEmpty || !line.startsWith('{')) {
      continue;
    }
    Map<String, dynamic> event;
    try {
      event = jsonDecode(line) as Map<String, dynamic>;
    } on FormatException {
      continue;
    }
    final type = event['type'];
    final id = event['testID'];
    if (id is! int) {
      continue;
    }
    if (type == 'testStart') {
      names[id] = event['name'] as String? ?? 'test';
    } else if (type == 'testDone') {
      final result = event['result'] as String? ?? 'failure';
      final success =
          event['hidden'] == true || result == 'success' || result == 'skipped';
      results[id] =
          success ? (result == 'skipped' ? 'skipped' : 'passed') : 'failed';
      durations[id] = (event['time'] as num?)?.toInt() ?? 0;
    } else if (type == 'done') {
      totalTimeMs = (event['time'] as num?)?.toInt() ?? totalTimeMs;
    }
  }
  final passed = results.values.where((r) => r == 'passed').length;
  final failed = results.values.where((r) => r == 'failed').length;
  final skipped = results.values.where((r) => r == 'skipped').length;
  final buffer = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln(
      '<testsuite name="yacm flutter tests" tests="${results.length}" '
      'failures="$failed" errors="0" skipped="$skipped" '
      'time="${(totalTimeMs / 1000).toStringAsFixed(3)}">',
    );
  for (final id in results.keys) {
    final name = _escape(names[id] ?? 'test $id');
    final outcome = results[id];
    final time = ((durations[id] ?? 0) / 1000).toStringAsFixed(3);
    buffer.writeln('  <testcase name="$name" classname="yacm" time="$time">');
    if (outcome == 'failed') {
      buffer.writeln('    <failure message="test failed" type="failure"/>');
    } else if (outcome == 'skipped') {
      buffer.writeln('    <skipped/>');
    }
    buffer.writeln('  </testcase>');
  }
  buffer.writeln('</testsuite>');
  final outFile = File(outputPath);
  await outFile.parent.create(recursive: true);
  await outFile.writeAsString(buffer.toString());
  stdout.writeln(
    'junit.xml: total=${results.length} passed=$passed failed=$failed skipped=$skipped',
  );
}

String _escape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
