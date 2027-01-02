import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_piano/src/flags/pocketpiano_flag.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:flutter_piano/src/services/player.dart';
import 'package:flutter_piano/src/services/settings.dart';
import 'package:flutter_piano/src/services/injection.dart';
import 'package:flutter_piano/ui/screens/app.dart';
import 'package:flutter_piano/ui/widgets/piano_view.dart';
import 'package:flutter_piano/src/version.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:observability_flutter/observability_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockPlayerService extends Mock implements PlayerService {}
class MockSharedPreferences extends Mock implements SharedPreferences {}

void main() {
  late MockPlayerService mockPlayerService;
  late SettingsService settingsService;
  late MockSharedPreferences mockSharedPreferences;

  setUp(() async {
    mockPlayerService = MockPlayerService();
    mockSharedPreferences = MockSharedPreferences();
    
    // Stub SharedPreferences
    when(() => mockSharedPreferences.getBool(any())).thenReturn(null);
    when(() => mockSharedPreferences.getInt(any())).thenReturn(null);
    when(() => mockSharedPreferences.getDouble(any())).thenReturn(null);
    when(() => mockSharedPreferences.getString(any())).thenReturn(packageVersion);
    when(() => mockSharedPreferences.setBool(any(), any())).thenAnswer((_) async => true);
    when(() => mockSharedPreferences.setInt(any(), any())).thenAnswer((_) async => true);
    when(() => mockSharedPreferences.setDouble(any(), any())).thenAnswer((_) async => true);
    when(() => mockSharedPreferences.setString(any(), any())).thenAnswer((_) async => true);

    settingsService = SettingsService(mockSharedPreferences);
    
    await getIt.reset();
    addTearDown(getIt.reset);
    getIt.registerSingleton<PlayerService>(mockPlayerService);
    getIt.registerSingleton<SettingsService>(settingsService);
    getIt.registerSingleton<SharedPreferences>(mockSharedPreferences);
  });

  testWidgets('renders App correctly', (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1024, 768));
    await tester.pumpWidget(const ThePocketPiano());
    
    // Wait for GoRouter to initialize and navigate
    for(int i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();

    expect(find.byType(ThePocketPiano), findsOneWidget);
    expect(find.byType(ObservabilityRageTapDetector), findsOneWidget);
    // Use predicate to avoid type mismatch issues just in case
    expect(find.byWidgetPredicate((w) => w.runtimeType.toString() == 'Home'), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byType(PianoView), findsWidgets);
  });

  testWidgets('Home emits screen.view and ui.env.snapshot via Wave 2 + Wave 3 wiring', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final reactiveSettings = SettingsService(prefs);

    final obs = await ObservabilityFlutter.init(
      appSlug: 'pocketpiano',
      appWriteKey: '',
      appVersion: packageVersion,
      flagDefaults: PocketPianoFlag.defaultMap,
      entitlementTier: EntitlementTier.free,
      sharedPreferences: prefs,
      telemetryStorage: MemoryTelemetryStorage(),
      logStore: MemoryRotatingLogStore(),
      wireCrashHandlers: false,
      wireLifecycleFlush: false,
      captureEnvironmentSnapshot: true,
      captureColdStart: true,
      captureFrameJank: true,
      refreshFlagsOnInit: false,
      periodicFlushInterval: Duration.zero,
    );
    addTearDown(obs.dispose);

    await getIt.reset();
    addTearDown(getIt.reset);
    getIt.registerSingleton<PlayerService>(mockPlayerService);
    getIt.registerSingleton<SettingsService>(reactiveSettings);
    getIt.registerSingleton<SharedPreferences>(prefs);
    getIt.registerSingleton<Observability>(obs);

    await tester.binding.setSurfaceSize(const Size(1024, 768));
    await tester.pumpWidget(const ThePocketPiano());
    await tester.pumpAndSettle();

    expect(obs.telemetry.entitlementTier, EntitlementTier.free);
    expect(obs.frameJankMonitor?.isRunning, isTrue);
    expect(
      obs.telemetry.client.recentEvents
          .any((e) => e['eventName'] == ObsEventNames.uiEnvSnapshot),
      isTrue,
    );
    expect(
      obs.telemetry.client.recentEvents
          .any((e) => e['eventName'] == ObsEventNames.screenView),
      isTrue,
    );

    // Stop the 60s periodic jank timer synchronously before FakeAsync teardown;
    // full async teardown runs in addTearDown(obs.dispose).
    obs.frameJankMonitor?.dispose();
  });

  testWidgets('Home reacts to OFREP flag updates without restart', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final reactiveSettings = SettingsService(prefs);
    var splitFlagValue = true;

    final obs = await ObservabilityFlutter.init(
      appSlug: 'pocketpiano',
      appWriteKey: 'pk_pocketpiano_test',
      appVersion: packageVersion,
      flagDefaults: PocketPianoFlag.defaultMap,
      entitlementTier: EntitlementTier.free,
      sharedPreferences: prefs,
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/ofrep/v1/evaluate/flags')) {
          return http.Response(
            jsonEncode({
              'flags': [
                {
                  'key': PocketPianoFlag.splitKeyboard,
                  'value': splitFlagValue,
                  'reason': 'TARGETING_MATCH',
                  'metadata': {
                    'valueType': 'BOOL',
                    'fallback': true,
                    'killSwitch': !splitFlagValue,
                    'experimentalEligible': false,
                    'source': splitFlagValue ? 'git_base' : 'kill_switch',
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

    await getIt.reset();
    addTearDown(getIt.reset);
    getIt.registerSingleton<PlayerService>(mockPlayerService);
    getIt.registerSingleton<SettingsService>(reactiveSettings);
    getIt.registerSingleton<SharedPreferences>(prefs);
    getIt.registerSingleton<Observability>(obs);

    await tester.binding.setSurfaceSize(const Size(1024, 768));
    await tester.pumpWidget(const ThePocketPiano());
    await tester.pumpAndSettle();

    // Initially splitKeyboard flag is true and viewport height > 600 -> 2 PianoViews.
    expect(find.byType(PianoView), findsNWidgets(2));

    // Remote OFREP refresh turns split_keyboard off -> Home rebuilds reactively to 1 PianoView.
    splitFlagValue = false;
    await obs.flags.refresh(applyImmediately: true);
    await tester.pumpAndSettle();

    expect(find.byType(PianoView), findsOneWidget);
  });

  testWidgets('Compact mobile AppBar avoids clipping controls at 320px width', (
    WidgetTester tester,
  ) async {
    when(() => mockPlayerService.stopSustain()).thenAnswer((_) async {});
    when(() => mockPlayerService.setSustain(any())).thenReturn(null);

    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const ThePocketPiano());
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(tester.takeException(), isNull);
    final appBarRect = tester.getRect(find.byType(AppBar));
    final settingsRect = tester.getRect(find.byIcon(LucideIcons.settings));
    final switchRect = tester.getRect(find.byType(ShadSwitch));

    // All AppBar controls stay inside the 320px viewport without clipping.
    expect(settingsRect.right, lessThanOrEqualTo(appBarRect.right));
    expect(switchRect.right, lessThanOrEqualTo(settingsRect.left));
    expect(switchRect.left, greaterThan(appBarRect.left));

    // Toggling sustain switch on compact mobile works cleanly.
    await tester.tap(find.byType(ShadSwitch));
    await tester.pump(const Duration(milliseconds: 100));
    verify(() => mockPlayerService.setSustain(true)).called(1);
  });

  testWidgets('exp_sustain_pedal gates on-screen sustain pedal control cleanly', (
    WidgetTester tester,
  ) async {
    when(() => mockPlayerService.stopSustain()).thenAnswer((_) async {});
    when(() => mockPlayerService.setSustain(any())).thenReturn(null);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final reactiveSettings = SettingsService(prefs);
    var sustainPedalEnabled = false;

    final obs = await ObservabilityFlutter.init(
      appSlug: 'pocketpiano',
      appWriteKey: 'pk_pocketpiano_test',
      appVersion: packageVersion,
      flagDefaults: PocketPianoFlag.defaultMap,
      entitlementTier: EntitlementTier.free,
      sharedPreferences: prefs,
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/ofrep/v1/evaluate/flags')) {
          return http.Response(
            jsonEncode({
              'flags': [
                {
                  'key': PocketPianoFlag.expSustainPedal,
                  'value': sustainPedalEnabled,
                  'reason': sustainPedalEnabled ? 'TARGETING_MATCH' : 'DEFAULT',
                  'metadata': {
                    'valueType': 'BOOL',
                    'fallback': false,
                    'killSwitch': false,
                    'experimentalEligible': true,
                    'experimentalDefaultOn': true,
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

    await getIt.reset();
    addTearDown(getIt.reset);
    getIt.registerSingleton<PlayerService>(mockPlayerService);
    getIt.registerSingleton<SettingsService>(reactiveSettings);
    getIt.registerSingleton<SharedPreferences>(prefs);
    getIt.registerSingleton<Observability>(obs);

    await tester.binding.setSurfaceSize(const Size(1024, 768));
    await tester.pumpWidget(const ThePocketPiano());
    await tester.pumpAndSettle();

    // Default OFF -> experimental sustain pedal bar is hidden.
    expect(find.byKey(const ValueKey('exp_sustain_pedal_control')), findsNothing);

    // Enabling via OFREP refresh shows the sustain pedal bar reactively.
    sustainPedalEnabled = true;
    await obs.flags.refresh(applyImmediately: true);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('exp_sustain_pedal_control')),
      findsOneWidget,
    );

    // Tapping the latch button toggles sustain ON then OFF.
    await tester.tap(find.byKey(const ValueKey('exp_sustain_pedal_latch')));
    await tester.pump();
    verify(() => mockPlayerService.setSustain(true)).called(1);

    await tester.tap(find.byKey(const ValueKey('exp_sustain_pedal_latch')));
    await tester.pump();
    verify(() => mockPlayerService.stopSustain()).called(1);

    // Press-and-hold momentary pedal engages on down and releases on up.
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('exp_sustain_pedal_control'))),
    );
    await tester.pump();
    verify(() => mockPlayerService.setSustain(true)).called(1);
    await gesture.up();
    await tester.pump();
    verify(() => mockPlayerService.stopSustain()).called(1);

    // Turning the flag OFF hides the pedal bar again reactively.
    sustainPedalEnabled = false;
    await obs.flags.refresh(applyImmediately: true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('exp_sustain_pedal_control')), findsNothing);
  });
}
