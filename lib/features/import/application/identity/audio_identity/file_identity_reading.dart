import '../../../domain/entities/media_file_binding.dart';
import '../../../domain/services/audio_byte_source.dart';
import '../../../domain/services/range_cached_audio_byte_source.dart';
import 'audio_identity_reader.dart';
import 'tag_fingerprint_reader.dart';

/// A file's audio identity and the state it was read in (BUG-09). Shared by
/// the library scan (`FileIdentityService`) and the first-sight baseline of
/// bindings that have none (`BindingIdentityBaseline`), so both read and
/// record a file the same way.
class FileIdentityReading {
  const FileIdentityReading({
    required this.identity,
    required this.fileSizeBytes,
    required this.modifiedAt,
    this.failure,
    this.tagFingerprint,
  });

  /// Reads [source]'s audio identity with its full hash, and its tags'
  /// fingerprint. [knownSize] and [knownModifiedAt] are the file's state
  /// when the caller already has it; otherwise [source] is asked. The
  /// caller opens and closes [source].
  static Future<FileIdentityReading> read(
    AudioByteSource source, {
    required AudioIdentityReader reader,
    required TagFingerprintReader tagReader,
    int? knownSize,
    DateTime? knownModifiedAt,
  }) async {
    final size = knownSize ?? await source.length();
    final modifiedAt = knownModifiedAt ?? await source.modifiedAt();
    final read = await reader.read(source);
    final sampled = read.identity;
    final hash = sampled == null
        ? null
        : await reader.fullHash(source, sampled.region);
    return FileIdentityReading(
      identity: hash == null ? null : sampled!.withFullHash(hash),
      failure:
          read.failure ??
          (hash == null ? AudioIdentityFailure.unreadable : null),
      fileSizeBytes: size,
      modifiedAt: modifiedAt,
      tagFingerprint: await tagReader.read(
        RangeCachedAudioByteSource(source, knownLength: size),
      ),
    );
  }

  /// The tags' fingerprint (Refinement B); null when the tags could not be
  /// walked with confidence.
  final TagFingerprint? tagFingerprint;

  FileIdentityReading withTagFingerprint(TagFingerprint fingerprint) =>
      FileIdentityReading(
        identity: identity,
        fileSizeBytes: fileSizeBytes,
        modifiedAt: modifiedAt,
        failure: failure,
        tagFingerprint: fingerprint,
      );

  /// Null when the audio could not be read with confidence. Always holds a
  /// full hash when set.
  final AudioIdentity? identity;

  /// Why there is no [identity]: the file could not be read now (which says
  /// nothing about its audio), or its layout is not one the rules accept.
  final AudioIdentityFailure? failure;
  final int? fileSizeBytes;
  final DateTime? modifiedAt;

  /// The identity columns of this reading, to write over [stored] (the
  /// binding's row before this write, if it has one). Requires [identity].
  ///
  /// A tag fingerprint that could not be read this time (a temporary access
  /// error, or tags that cannot be walked) proves nothing about the tags,
  /// so the last trusted one is kept while the file is evidently the one it
  /// was taken from: the same size, time and audio. It is cleared only when
  /// the file itself changed, which proves it stale.
  Map<String, Object?> identityColumns({required MediaFileBinding? stored}) {
    final identity = this.identity!;
    final keepStoredFingerprint =
        tagFingerprint == null &&
        stored?.tagFingerprint != null &&
        _isFileOf(stored!);
    return {
      'audio_signature': identity.signature,
      'audio_full_hash': identity.fullHash,
      'signature_version': identity.version,
      'file_size_bytes': fileSizeBytes,
      'modified_at': modifiedAt?.toUtc().toIso8601String(),
      if (!keepStoredFingerprint) 'tag_fingerprint': tagFingerprint?.value,
    };
  }

  /// This reading is of the very file [stored] describes: its size and time
  /// are unchanged and, where an audio identity of the same rules is
  /// stored, so is its audio. Without one, size and time are the evidence,
  /// as for an unchanged file (R1).
  bool _isFileOf(MediaFileBinding stored) {
    final identity = this.identity!;
    final sameSizeAndTime =
        stored.fileSizeBytes != null &&
        stored.fileSizeBytes == fileSizeBytes &&
        stored.modifiedAt != null &&
        stored.modifiedAt!.toUtc() == modifiedAt?.toUtc();
    if (!sameSizeAndTime) return false;
    final comparable =
        stored.audioSignature != null &&
        stored.signatureVersion == identity.version;
    if (!comparable) return true;
    return stored.audioSignature == identity.signature &&
        (stored.audioFullHash == null ||
            stored.audioFullHash == identity.fullHash);
  }
}
