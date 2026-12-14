// F1-1: the cache identity comes from the existing file binding, and only
// while the file is unchanged since its scan.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis_cache/audio_content_identity.dart';

final _scanned = DateTime.utc(2026, 12, 1, 10);

AudioContentIdentity? _identity({
  String? signature = 'v1:1000:abc',
  String? fullHash = 'full',
  int? version = 1,
  int? recordedSize = 5000,
  DateTime? recordedAt,
  int currentSize = 5000,
  DateTime? currentAt,
}) => AudioContentIdentity.fromBinding(
  audioSignature: signature,
  audioFullHash: fullHash,
  signatureVersion: version,
  currentSignatureVersion: 1,
  recordedSizeBytes: recordedSize,
  recordedModifiedAt: recordedAt ?? _scanned,
  currentSizeBytes: currentSize,
  currentModifiedAt: currentAt ?? _scanned,
);

void main() {
  test('an unchanged, signed file has its binding identity', () {
    final identity = _identity()!;
    expect(identity.signature, 'v1:1000:abc');
    expect(identity.fullHash, 'full');
    expect(
      _identity(currentAt: _scanned.toLocal()),
      identity,
      reason: 'the same moment in another zone',
    );
  });

  test('a file changed since its scan has no identity: never looked up or '
      'stored under the old one', () {
    expect(_identity(currentSize: 5001), isNull);
    expect(
      _identity(currentAt: _scanned.add(const Duration(seconds: 1))),
      isNull,
    );
  });

  test('no signature (a non-MP3 file today), old rules or no recorded scan '
      'means no identity', () {
    expect(_identity(signature: null), isNull);
    expect(_identity(signature: ''), isNull);
    expect(_identity(version: null), isNull);
    expect(_identity(version: 2), isNull);
    expect(_identity(recordedSize: null), isNull);
  });

  test('a full hash is optional; an empty one counts as unknown', () {
    expect(_identity(fullHash: null)!.fullHash, isNull);
    expect(_identity(fullHash: '')!.fullHash, isNull);
  });

  test('full hashes disagree only when both are known and differ', () {
    const known = AudioContentIdentity.justRead('v1:1:a', 'h1');
    const unknown = AudioContentIdentity.justRead('v1:1:a');
    expect(known.agreesWith('h1'), isTrue);
    expect(known.agreesWith(null), isTrue);
    expect(unknown.agreesWith('h1'), isTrue);
    expect(known.agreesWith('h2'), isFalse);
  });
}
