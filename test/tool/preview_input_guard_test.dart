// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10), security: the read-only
// test tools refuse archives, preference, datastore, auth, credential and
// session files, and anything in phone_backups but an explicitly permitted
// database copy. Paths only: nothing here exists or is opened.
import 'package:flutter_test/flutter_test.dart';

import 'support/preview_input_guard.dart';

void main() {
  const db = PreviewInputKind.database;
  const json = PreviewInputKind.json;
  const out = PreviewInputKind.outputFolder;

  void refused(String path, PreviewInputKind kind, {List<String>? permit}) =>
      expect(
        () => PreviewInputGuard.check(
          path,
          kind: kind,
          permittedBackupCopies: permit ?? const [],
        ),
        throwsA(isA<PreviewInputRefused>()),
        reason: path,
      );

  void allowed(String path, PreviewInputKind kind, {List<String>? permit}) =>
      expect(
        PreviewInputGuard.check(
          path,
          kind: kind,
          permittedBackupCopies: permit ?? const [],
        ),
        path,
      );

  test('archives are refused, whatever they are called', () {
    for (final path in [
      'C:/dev/sonus/test_runs/x/app_data.tar',
      'C:/dev/sonus/test_runs/x/APP_DATA_COPY.TAR',
      'C:/work/backup.tar.gz',
      'C:/work/backup.tgz',
      'C:/work/backup.zip',
      'C:/work/backup.ab',
      'C:/work/release.apk',
    ]) {
      refused(path, db);
      refused(path, json);
    }
    refused('C:/work/app_data.tar/inner.db', db);
  });

  test('preferences, datastore and app-data trees are refused', () {
    refused('C:/x/shared_prefs/FlutterSharedPreferences.xml', json);
    refused(r'C:\x\shared_prefs\copy.db', db);
    refused('C:/x/files/datastore/FlutterSharedPreferences.preferences_pb', db);
    refused('C:/x/datastore/prefs.json', json);
    refused('C:/x/app_data/databases/sonus.db', db);
    refused('C:/x/shared_prefs', out);
  });

  test('auth, credential, key and session records are refused', () {
    for (final name in [
      'auth_session.json',
      'credentials.json',
      'supabase_token.json',
      'sessions.db',
      'secret.db',
      'staging.env',
      'release.jks',
      'upload.keystore',
      'cert.pem',
      'prefs.xml',
    ]) {
      refused('C:/work/$name', name.endsWith('.db') ? db : json);
    }
  });

  test('phone_backups is refused unless the exact database copy is '
      'permitted', () {
    const copy =
        'C:/dev/sonus/phone_backups/2026-12-09-x/check-1/before-db-a.db';
    refused(copy, db);
    allowed(copy, db, permit: [copy]);
    allowed(copy.replaceAll('/', r'\'), db, permit: [copy]);
    refused(
      'C:/dev/sonus/phone_backups/2026-12-09-x/check-1/other.db',
      db,
      permit: [copy],
    );
    refused(
      'C:/dev/sonus/phone_backups/2026-12-09-x/check-1/rules.json',
      json,
      permit: [copy],
    );
    refused(
      'C:/dev/sonus/phone_backups/2026-12-09-x/../x/app_data.tar',
      db,
      permit: [copy],
    );
    refused('C:/dev/sonus/phone_backups/new-run', out);
  });

  test('the Phase 1 inputs and outputs are allowed', () {
    allowed(
      'C:/dev/sonus/test_runs/2026-12-10-chart-admin/preview_work/source_copy.db',
      db,
    );
    allowed(
      'C:/dev/sonus/test_runs/2026-12-10-chart-admin/preview_work/device_rule_starts.json',
      json,
    );
    allowed('C:/dev/sonus/test_runs/2026-12-10-chart-admin/phase2/flo', out);
  });

  test('a database input must be a database; a JSON input JSON', () {
    refused('C:/work/listening.csv', db);
    refused('C:/work/rules.db', json);
    refused('', db);
  });
}
