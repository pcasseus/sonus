/// Sonus 1.7 AutoLyrics, AL3: the recognition models Sonus can use, each
/// pinned by exact size and SHA-256 (owner decision O9), and where they may
/// be downloaded from (an open owner decision).
library;

/// One installable model file.
class AsrModelDescriptor {
  const AsrModelDescriptor({
    required this.id,
    required this.fileName,
    required this.sizeBytes,
    required this.sha256,
    required this.label,
    required this.dtwPreset,
    required this.language,
  });

  /// Stable id, for settings and logs.
  final String id;

  /// The file name in the model folder and at the download location.
  final String fileName;

  /// The exact size; a file of any other size is never loaded.
  final int sizeBytes;

  /// Lower-case hex SHA-256; checked on the device before every load.
  final String sha256;

  /// The model as recorded with every result (`engine`), after the engine
  /// name: for example `small.en q5_1`.
  final String label;

  /// The whisper.cpp DTW alignment-heads preset for word timing.
  final String dtwPreset;

  /// The one language the model recognises.
  final String language;
}

/// The models Sonus knows. Owner decision O1: `small.en` is the baseline.
abstract final class AsrModelCatalog {
  /// `small.en`, 5-bit quantised: the file the AL0 host study measured
  /// (AL0 report section 3, 31.5 % host WER on 20 songs, which is draft
  /// quality and not a release standard). Size and SHA-256 are the Hugging
  /// Face LFS values of `ggerganov/whisper.cpp` at commit
  /// `5359861c739e955e79d9a303bcbc70fb988958b1`, and match the file AL0
  /// downloaded.
  static const smallEnQ5_1 = AsrModelDescriptor(
    id: 'whisper-small.en-q5_1',
    fileName: 'ggml-small.en-q5_1.bin',
    sizeBytes: 190098681,
    sha256: 'bfdff4894dcb76bbf647d56263ea2a96645423f1669176f4844a1bf8e478ad30',
    label: 'small.en q5_1',
    dtwPreset: 'small.en',
    language: 'en',
  );

  /// `small.en` at full (16-bit) precision: the file the licence review
  /// pinned. 2.6 times larger; not measured by AL0.
  static const smallEnF16 = AsrModelDescriptor(
    id: 'whisper-small.en',
    fileName: 'ggml-small.en.bin',
    sizeBytes: 487614201,
    sha256: 'c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d',
    label: 'small.en f16',
    dtwPreset: 'small.en',
    language: 'en',
  );

  /// The model AutoLyrics uses: the one whose accuracy was measured.
  static const AsrModelDescriptor defaultModel = smallEnQ5_1;

  static const List<AsrModelDescriptor> all = [smallEnQ5_1, smallEnF16];
}

/// Where model files are downloaded from.
///
/// **The location is an open owner decision** (Hugging Face directly, or
/// self-hosting, which may cost money). Until it is made, the production
/// value is [undecided] and nothing is downloaded. A build can be pointed at
/// a location without a code change through the
/// `SONUS_ASR_MODEL_BASE_URL` define (an `https` folder URL ending in `/`);
/// whatever the location, every file is checked against its pinned size and
/// SHA-256 before it is kept.
class AsrModelHosting {
  const AsrModelHosting._(this.baseUri);

  /// No location: downloads are refused.
  const AsrModelHosting.undecided() : baseUri = null;

  /// A location: an `https` folder. Anything else is refused.
  factory AsrModelHosting.at(Uri baseUri) {
    if (baseUri.scheme != 'https' ||
        baseUri.host.isEmpty ||
        !baseUri.path.endsWith('/') ||
        baseUri.hasQuery ||
        baseUri.hasFragment ||
        baseUri.userInfo.isNotEmpty) {
      throw ArgumentError.value(baseUri, 'baseUri', 'must be an https folder');
    }
    return AsrModelHosting._(baseUri);
  }

  /// The build's location: [undecided] unless the define names one.
  factory AsrModelHosting.fromEnvironment() {
    const configured = String.fromEnvironment('SONUS_ASR_MODEL_BASE_URL');
    if (configured.isEmpty) return const AsrModelHosting.undecided();
    return AsrModelHosting.at(Uri.parse(configured));
  }

  /// A candidate the owner may approve, kept here so its exact form is on
  /// record. Pinned to a commit, never `main`. **Not used** unless chosen.
  static final Uri huggingFaceCandidate = Uri.parse(
    'https://huggingface.co/ggerganov/whisper.cpp/resolve/'
    '5359861c739e955e79d9a303bcbc70fb988958b1/',
  );

  final Uri? baseUri;

  bool get isDecided => baseUri != null;

  /// Where [model] is downloaded from, or null while [undecided].
  Uri? urlFor(AsrModelDescriptor model) => baseUri?.resolve(model.fileName);
}
