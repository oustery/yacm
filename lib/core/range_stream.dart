import 'dart:typed_data';

/// Reads a byte range from a source in fixed-size chunks, reassembling them
/// in order. Used for streaming large ranges without loading them at once;
/// a failed chunk is retried a few times ("докачка чанками").
class ChunkedRangeReader {
  ChunkedRangeReader({
    required this.readChunk,
    this.chunkLength = 512 * 1024,
    this.maxRetriesPerChunk = 2,
    Future<void> Function(Duration delay)? sleep,
  }) : _sleep = sleep ?? ((delay) => Future<void>.delayed(delay));

  /// Fetches bytes `[start, endExclusive)` from the underlying source.
  final Future<Uint8List> Function(int start, int endExclusive) readChunk;
  final int chunkLength;
  final int maxRetriesPerChunk;
  final Future<void> Function(Duration) _sleep;

  Future<Uint8List> read(int start, int endExclusive) async {
    if (start < 0 || endExclusive < start) {
      throw ArgumentError('invalid range [$start, $endExclusive)');
    }
    final out = BytesBuilder(copy: false);
    var position = start;
    while (position < endExclusive) {
      final chunkEnd = position + chunkLength > endExclusive
          ? endExclusive
          : position + chunkLength;
      out.add(await _readWithRetry(position, chunkEnd));
      position = chunkEnd;
    }
    return out.toBytes();
  }

  Future<Uint8List> _readWithRetry(int start, int endExclusive) async {
    var attempt = 0;
    while (true) {
      try {
        return await readChunk(start, endExclusive);
      } catch (_) {
        if (attempt >= maxRetriesPerChunk) {
          rethrow;
        }
        attempt++;
        await _sleep(Duration(milliseconds: 500 * attempt));
      }
    }
  }
}

/// Parses an HTTP Range header (`bytes=start-end`, `bytes=start-`,
/// `bytes=-suffix`) against a resource of [totalSize] bytes.
/// Returns the inclusive `[start, end]` tuple, or null when the header is
/// absent, unsatisfiable or malformed (caller responds 200 or 416).
(int, int)? parseRangeHeader(String? header, int totalSize) {
  if (header == null || totalSize <= 0) {
    return null;
  }
  final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header.trim());
  if (match == null) {
    return null;
  }
  final startPart = match.group(1)!;
  final endPart = match.group(2)!;
  if (startPart.isEmpty && endPart.isEmpty) {
    return null;
  }
  if (startPart.isEmpty) {
    final suffix = int.parse(endPart);
    if (suffix <= 0) {
      return null;
    }
    final start = totalSize - suffix < 0 ? 0 : totalSize - suffix;
    return (start, totalSize - 1);
  }
  final start = int.parse(startPart);
  if (start >= totalSize) {
    return null;
  }
  final end = endPart.isEmpty || int.parse(endPart) >= totalSize
      ? totalSize - 1
      : int.parse(endPart);
  if (end < start) {
    return null;
  }
  return (start, end);
}
