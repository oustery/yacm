import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yacm/core/range_stream.dart';
import '../ci_probe.dart';

void main() {
  probeSuite('unit/range_stream_test.dart');
  tearDownAll(() => probeDone('unit/range_stream_test.dart'));
  group('ChunkedRangeReader', () {
    test('splits range into chunks and reassembles', () async {
      final calls = <List<int>>[];
      final reader = ChunkedRangeReader(
        chunkLength: 10,
        readChunk: (start, endExclusive) async {
          calls.add(<int>[start, endExclusive]);
          return Uint8List.fromList(
            List<int>.generate(endExclusive - start, (i) => start + i),
          );
        },
      );
      final data = await reader.read(0, 35);
      expect(calls, <List<int>>[
        <int>[0, 10],
        <int>[10, 20],
        <int>[20, 30],
        <int>[30, 35],
      ]);
      expect(data.length, 35);
      expect(data[34], 34);
    });

    test('retries failed chunks', () async {
      var attempts = 0;
      final sleeps = <Duration>[];
      final reader = ChunkedRangeReader(
        chunkLength: 100,
        maxRetriesPerChunk: 2,
        sleep: (d) async => sleeps.add(d),
        readChunk: (start, end) async {
          attempts++;
          if (attempts < 2) {
            throw StateError('flaky');
          }
          return Uint8List.fromList(List<int>.filled(end - start, 7));
        },
      );
      final data = await reader.read(0, 10);
      expect(data, Uint8List.fromList(List<int>.filled(10, 7)));
      expect(sleeps, isNotEmpty);
    });

    test('rejects invalid ranges', () {
      final reader =
          ChunkedRangeReader(readChunk: (s, e) async => Uint8List(0));
      expect(
        () => reader.read(-1, 5),
        throwsArgumentError,
      );
      expect(
        () => reader.read(5, 2),
        throwsArgumentError,
      );
    });
  });

  group('parseRangeHeader', () {
    test('closed range', () {
      expect(parseRangeHeader('bytes=0-4', 100), (0, 4));
      expect(parseRangeHeader('bytes=50-99', 100), (50, 99));
    });

    test('open range clamps to size', () {
      expect(parseRangeHeader('bytes=10-', 100), (10, 99));
      expect(parseRangeHeader('bytes=200-', 100), isNull);
    });

    test('suffix range', () {
      expect(parseRangeHeader('bytes=-5', 100), (95, 99));
      expect(parseRangeHeader('bytes=-500', 3), (0, 2));
    });

    test('invalid headers return null', () {
      expect(parseRangeHeader(null, 100), isNull);
      expect(parseRangeHeader('chars=0-4', 100), isNull);
      expect(parseRangeHeader('bytes=-', 100), isNull);
      expect(parseRangeHeader('bytes=50-40', 100), isNull);
      expect(parseRangeHeader('bytes=0-4', 0), isNull);
    });
  });
}
