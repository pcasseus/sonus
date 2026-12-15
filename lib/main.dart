import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'app/sonus_app.dart';
import 'core/design/sonus_font_licenses.dart';
import 'core/lyrics/auto_lyrics/engine/auto_lyrics_engine_licenses.dart';
import 'features/account/application/config/account_bootstrapper.dart';
import 'features/account/application/config/account_environment_config.dart';
import 'features/homecoming/presentation/typography/homecoming_font_licenses.dart';
import 'features/player/application/services/media_session/media_session_bootstrap.dart';
import 'features/settings/application/controllers/appearance_controller.dart';
import 'features/settings/application/launcher_icon/launcher_icon_sync.dart';
import 'features/settings/data/appearance_install_marker.dart';
import 'features/settings/data/appearance_preferences_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // The bundled Fraunces font's licence (SIL OFL 1.1) on the licences page.
  registerHomecomingFontLicenses();
  registerSonusFontLicenses();
  // Sonus 1.7 AL3: the on-device recogniser (whisper.cpp, ggml) and the
  // Whisper model notices (MIT).
  registerAutoLyricsEngineLicenses();

  // App Update 1.5 (B2-D3): decide once whether this is a new installation
  // (Sonus Signal) before anything below can create Sonus settings or the
  // library database. Never blocks startup; see AppearanceInstallClassifier.
  await AppearanceInstallClassifier.platform().ensure();

  // Appearance is loaded before the first frame, so the app opens directly
  // in the user's theme instead of showing the default briefly. Settings
  // only; nothing here opens the database.
  final appearance = await AppearanceController.preload(
    store: AppearancePreferencesStore(),
  );

  // App Update 1.5: the launcher icon follows the theme, switched only
  // while Sonus is in the background. For the life of the process.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    LauncherIconSync(
      appearance: appearance,
      platform: const MethodChannelLauncherIconPlatform(),
    ).start();
  }

  final config = AccountEnvironmentConfig.fromEnvironment();

  final accountBootstrap = await AccountBootstrapper.initialize(config);

  // Once per process: the media session outlives app reloads.
  final mediaSession = await MediaSessionBootstrap.start();

  runApp(
    SonusApp(
      accountRepository: accountBootstrap.repository,
      mediaSession: mediaSession,
      appearanceController: appearance,
    ),
  );
}
