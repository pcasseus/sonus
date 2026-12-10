import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'sonus_font_catalog.dart';

bool _registered = false;

/// The bundled Expression families registered here (B3 S2). Fraunces is
/// registered with the Homecoming fonts (registerHomecomingFontLicenses).
@visibleForTesting
List<SonusFontFamily> get expressionLicensedFamilies => [
  for (final family in SonusFontCatalog.bundled)
    if (family.family != 'Fraunces') family,
];

/// Adds each bundled Expression family's licence (SIL OFL 1.1, or Apache
/// 2.0 for Permanent Marker) to the app's licences page, one entry per
/// family. Safe to call more than once; texts are read only when the page
/// asks.
void registerSonusFontLicenses({AssetBundle? bundle}) {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() async* {
    for (final family in expressionLicensedFamilies) {
      final text = await (bundle ?? rootBundle).loadString(
        family.licenceAsset!,
      );
      yield LicenseEntryWithLineBreaks([family.family], text);
    }
  });
}

/// Lets a test register again after `LicenseRegistry.reset()`.
@visibleForTesting
void resetSonusFontLicensesForTest() => _registered = false;
