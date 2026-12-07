import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The OFL text shipped with the bundled Fraunces files.
const String frauncesLicenseAsset = 'assets/fonts/fraunces/OFL.txt';

bool _registered = false;

/// Adds the Fraunces licence (SIL OFL 1.1) to the app's licences page.
/// Safe to call more than once; the text is read only when the page asks.
void registerHomecomingFontLicenses({AssetBundle? bundle}) {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() async* {
    final text = await (bundle ?? rootBundle).loadString(frauncesLicenseAsset);
    yield LicenseEntryWithLineBreaks(const ['Fraunces'], text);
  });
}

/// Lets a test register again after `LicenseRegistry.reset()`.
@visibleForTesting
void resetHomecomingFontLicensesForTest() => _registered = false;
