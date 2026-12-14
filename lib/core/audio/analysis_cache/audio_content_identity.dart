import 'package:flutter/foundation.dart';

/// App Update 1.7 Audio Lab, F1-1: what the analysis cache is keyed by.
///
/// This is the existing permanent audio identity of a file binding
/// (BUG-09), not a new fingerprint:
/// - [signature]: `audio_signature`, the length of the audio plus a SHA-256
///   of its first and last 64 KiB. Tag edits, renames and moves keep it;
///   identical copies share it.
/// - [fullHash]: `audio_full_hash`, SHA-256 of every audio byte, when the
///   binding has it. The signature only samples the audio, so the cache
///   uses a known full hash to refuse a row made from different audio.
///
/// Limits, documented in the F1-1 report:
/// - Only MP3 files have a signature today, so only they can be cached.
/// - A binding's identity describes the file when it was last scanned.
///   [fromBinding] accepts it only while the file's size and modification
///   time still match that scan, so a file changed since is never looked
///   up (or stored) under its old identity.
@immutable
class AudioContentIdentity {
  const AudioContentIdentity._(this.signature, this.fullHash);

  final String signature;
  final String? fullHash;

  /// The identity of a binding's file, or null when it cannot be trusted:
  /// no signature, signature rules other than [currentSignatureVersion],
  /// no recorded size or time, or a file that changed since its scan.
  static AudioContentIdentity? fromBinding({
    required String? audioSignature,
    required String? audioFullHash,
    required int? signatureVersion,
    required int currentSignatureVersion,
    required int? recordedSizeBytes,
    required DateTime? recordedModifiedAt,
    required int currentSizeBytes,
    required DateTime currentModifiedAt,
  }) {
    if (audioSignature == null || audioSignature.isEmpty) return null;
    if (signatureVersion != currentSignatureVersion) return null;
    if (recordedSizeBytes == null || recordedModifiedAt == null) return null;
    if (recordedSizeBytes != currentSizeBytes) return null;
    if (!recordedModifiedAt.toUtc().isAtSameMomentAs(
      currentModifiedAt.toUtc(),
    )) {
      return null;
    }
    return AudioContentIdentity._(
      audioSignature,
      audioFullHash == null || audioFullHash.isEmpty ? null : audioFullHash,
    );
  }

  /// An identity just read from the file's own bytes (for example by the
  /// import's `AudioIdentityReader`), so it is current by construction.
  const AudioContentIdentity.justRead(this.signature, [this.fullHash])
    : assert(signature != '');

  /// Whether a row made from [storedFullHash] can describe this audio:
  /// false only when both full hashes are known and differ.
  bool agreesWith(String? storedFullHash) =>
      fullHash == null || storedFullHash == null || fullHash == storedFullHash;

  @override
  bool operator ==(Object other) =>
      other is AudioContentIdentity &&
      other.signature == signature &&
      other.fullHash == fullHash;

  @override
  int get hashCode => Object.hash(signature, fullHash);
}
