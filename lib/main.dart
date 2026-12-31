import 'dart:async';

import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:observability_flutter/observability_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'src/flags/pocketpiano_flag.dart';
import 'src/services/injection.dart';
import 'src/services/settings.dart';
import 'src/version.dart';
import 'ui/screens/app.dart';

/// Canonical telemetry hub URL (overridable via `--dart-define`).
const String kPocketPianoTelemetryBaseUrl = String.fromEnvironment(
  'TELEMETRY_BASE_URL',
  defaultValue: kDefaultTelemetryBaseUrl,
);

/// Public client write key (`pk_*`, injected via `--dart-define`).
const String kPocketPianoTelemetryAppKey = String.fromEnvironment(
  'TELEMETRY_APP_KEY',
);

final Logger _mainLog = Logger('pocketpiano.main');

/// Initializes Pocket Piano observability with a safe no-op fallback so corrupt
/// local storage never aborts `main()` before `runApp()`.
Future<Observability?> initPocketPianoObservability({
  DateTime? processStartedAt,
  @visibleForTesting Future<Observability> Function()? initializer,
}) async {
  try {
    final obs = await (initializer != null
        ? initializer()
        : ObservabilityFlutter.init(
            appSlug: 'pocketpiano',
            appWriteKey: kPocketPianoTelemetryAppKey,
            hubBaseUrl: kPocketPianoTelemetryBaseUrl,
            appVersion: packageVersion,
            flagDefaults: PocketPianoFlag.defaultMap,
            enableMandatoryStream: false,
            wireCrashHandlers: true,
            wireLifecycleFlush: true,
            captureEnvironmentSnapshot: true,
            captureColdStart: true,
            captureFrameJank: true,
            processStartedAt: processStartedAt,
            themeModeProvider: () => getIt.isRegistered<SettingsService>()
                ? getIt<SettingsService>().themeMode.value
                : ThemeMode.system,
            entitlementTier: EntitlementTier.free,
            sharedPreferences: getIt<SharedPreferences>(),
          ));
    obs.telemetry.setEntitlementTier(EntitlementTier.free);
    obs.telemetry.bindFlags(obs.flags);
    return obs;
  } catch (error, stackTrace) {
    _mainLog.warning(
      'Observability initialization failed; continuing with no-op fallback',
      error,
      stackTrace,
    );
    return null;
  }
}

void main() {
  final processStartedAt = DateTime.now().toUtc();
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      await configureDependencies();

      final obs = await initPocketPianoObservability(
        processStartedAt: processStartedAt,
      );
      if (obs != null) {
        getIt.registerSingleton<Observability>(obs);
      }

      runApp(const ThePocketPiano());
    },
    (Object error, StackTrace stackTrace) {
      _mainLog.severe('Uncaught zone error', error, stackTrace);
      final obs = ObservabilityFlutter.instance;
      if (obs != null) {
        obs.telemetry.recordPlatformError(error, stackTrace);
        unawaited(
          obs.telemetry.flushBestEffort(
            timeout: Observability.crashFlushTimeout,
          ),
        );
      }
    },
  );
}
