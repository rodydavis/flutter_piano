import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_piano/l10n/app_localizations.dart';
import 'package:flutter_piano/main.dart' show initPocketPianoObservability;
import 'package:flutter_piano/src/flags/pocketpiano_flag.dart';
import 'package:flutter_piano/src/services/settings.dart';
import 'package:flutter_piano/ui/screens/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
        entitlementTier: EntitlementTier.free,
        sharedPreferences: prefs,
        telemetryStorage: MemoryTelemetryStorage(),
        logStore: MemoryRotatingLogStore(),
        wireCrashHandlers: false,
        wireLifecycleFlush: false,
        captureEnvironmentSnapshot: false,
        captureColdStart: false,
        captureFrameJank: false,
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
      expect(obs.telemetry.entitlementTier, EntitlementTier.free);

      // Web companion upsell.shown emitted on native Settings mount.
      expect(
        obs.telemetry.client.recentEvents.any(
          (e) =>
              e['eventName'] == ObsEventNames.upsellShown &&
              (e['attrs'] as Map?)?[ObsAttr.appUpsellTriggerFeature] ==
                  'web_companion',
        ),
        isTrue,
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

  testWidgets(
    'Experimental flag toggle in Settings emits OTLP flag.experimental.toggle and sends OFREP experimental_opt_ins',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settings = SettingsService(prefs);
      final ofrepContexts = <Map<String, dynamic>>[];

      final obs = await ObservabilityFlutter.init(
        appSlug: 'pocketpiano',
        appWriteKey: 'pk_pocketpiano_test',
        appVersion: '2026.12.31+506',
        flagDefaults: PocketPianoFlag.defaultMap,
        entitlementTier: EntitlementTier.free,
        sharedPreferences: prefs,
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/ofrep/v1/evaluate/flags')) {
            final decoded = jsonDecode(request.body) as Map<String, dynamic>;
            ofrepContexts.add(
              Map<String, dynamic>.from(decoded['context'] as Map),
            );
            return http.Response(
              jsonEncode({
                'flags': [
                  {
                    'key': PocketPianoFlag.expSustainPedal,
                    'value': false,
                    'reason': 'DEFAULT',
                    'metadata': {
                      'valueType': 'BOOL',
                      'title': 'Sustain Pedal Control',
                      'description': 'Experimental on-screen sustain pedal.',
                      'fallback': false,
                      'killSwitch': false,
                      'experimentalEligible': true,
                      'source': 'git_base',
                    },
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
        telemetryStorage: MemoryTelemetryStorage(),
        logStore: MemoryRotatingLogStore(),
        wireCrashHandlers: false,
        wireLifecycleFlush: false,
        captureEnvironmentSnapshot: false,
        captureColdStart: false,
        captureFrameJank: false,
        refreshFlagsOnInit: false,
        periodicFlushInterval: Duration.zero,
      );
      addTearDown(obs.dispose);

      // Seed active snapshot with experimental-eligible flag.
      await obs.flags.refresh(applyImmediately: true);

      await tester.pumpWidget(
        ShadApp(
          localizationsDelegates: const [
            ...AppLocalizations.localizationsDelegates,
            GlobalShadLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: SettingsScreen(
            settings: settings,
            observability: obs,
            refreshFlagsOnExperimentalToggle: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final expSwitch = find.byKey(
        const ValueKey('experimental_flag_${PocketPianoFlag.expSustainPedal}'),
      );
      expect(expSwitch, findsOneWidget);
      await tester.ensureVisible(expSwitch);
      await tester.tap(expSwitch);
      await tester.pumpAndSettle();

      // 1) OTLP flag.experimental.toggle emitted immediately.
      final toggleEvents = obs.telemetry.client.recentEvents
          .where((e) => e['eventName'] == ObsEventNames.flagExperimentalToggle)
          .toList();
      expect(toggleEvents, isNotEmpty);
      final toggleAttrs =
          Map<String, Object?>.from(toggleEvents.last['attrs'] as Map);
      expect(toggleAttrs[ObsAttr.flagKey], PocketPianoFlag.expSustainPedal);
      expect(toggleAttrs[ObsAttr.flagEnabled], isTrue);

      // 2) OFREP evaluation context includes experimental_opt_ins.
      expect(ofrepContexts.length, greaterThanOrEqualTo(2));
      expect(
        ofrepContexts.last['experimental_opt_ins'],
        contains(PocketPianoFlag.expSustainPedal),
      );

      // 3) Rotating session emits flag.experimental.snapshot with active opt-in.
      obs.telemetry.rotateSession();
      final snapshotEvents = obs.telemetry.client.recentEvents
          .where(
            (e) => e['eventName'] == ObsEventNames.flagExperimentalSnapshot,
          )
          .toList();
      expect(snapshotEvents, isNotEmpty);
      final snapshotAttrs =
          Map<String, Object?>.from(snapshotEvents.last['attrs'] as Map);
      expect(
        snapshotAttrs[ObsAttr.flagExperimentalOptIns],
        contains(PocketPianoFlag.expSustainPedal),
      );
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
