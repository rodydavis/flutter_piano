import 'package:flutter/material.dart';
import 'package:flutter_piano/l10n/app_localizations.dart';
import 'package:flutter_piano/main.dart' show initPocketPianoObservability;
import 'package:flutter_piano/src/flags/pocketpiano_flag.dart';
import 'package:flutter_piano/src/services/settings.dart';
import 'package:flutter_piano/ui/screens/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:observability_flutter/observability_flutter.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'SettingsScreen shows Diagnostics & Privacy opt-out and Experimental Features',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settings = SettingsService(prefs);
      final obs = await ObservabilityFlutter.init(
        appSlug: 'pocketpiano',
        appWriteKey: '',
        appVersion: '2026.11.28+505',
        flagDefaults: PocketPianoFlag.defaultMap,
        sharedPreferences: prefs,
        telemetryStorage: MemoryTelemetryStorage(),
        logStore: MemoryRotatingLogStore(),
        wireCrashHandlers: false,
        wireLifecycleFlush: false,
        refreshFlagsOnInit: false,
        periodicFlushInterval: Duration.zero,
      );
      addTearDown(obs.dispose);

      await tester.pumpWidget(
        ShadApp(
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            GlobalShadLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsScreen(settings: settings, observability: obs),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Diagnostics & Privacy'), findsOneWidget);
      expect(find.text('Experimental Features'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('privacy_policy_link')),
        findsOneWidget,
      );
      expect(find.text('Privacy Policy'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('telemetry_opt_out_switch')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('beta_invite_code_field')),
        findsOneWidget,
      );

      final toggle = find.byKey(const ValueKey('telemetry_opt_out_switch'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(settings.enableTelemetry.value, isFalse);
      expect(obs.telemetry.enableTelemetry.value, isFalse);
      expect(prefs.getBool(ObservabilityPrefs.telemetryEnabledKey), isFalse);
    },
  );

  test(
    'initPocketPianoObservability returns null instead of throwing on corrupt storage',
    () async {
      final result = await initPocketPianoObservability(
        initializer: () async => throw StateError('Corrupt telemetry archive'),
      );
      expect(result, isNull);
    },
  );
}
