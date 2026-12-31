import 'dart:async';

import 'package:country_flags/country_flags.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_piano/l10n/app_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:observability_flutter/observability_flutter.dart';
import 'package:recase/recase.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../main.dart' show kPocketPianoTelemetryAppKey;
import '../../src/services/piano_analytics.dart';
import '../../src/services/settings.dart';
import '../../src/models/settings_models.dart';
import '../../src/version.dart';
import '../widgets/color_picker.dart';
import '../widgets/locale.dart';

class SettingsScreen extends HookWidget {
  const SettingsScreen({
    super.key,
    required this.settings,
    this.observability,
    this.refreshFlagsOnExperimentalToggle = false,
  });

  final SettingsService settings;
  final Observability? observability;

  /// Forces an immediate OFREP flag refresh (sending `experimental_opt_ins`)
  /// when toggling experimental features, even when `TELEMETRY_APP_KEY` is
  /// empty (useful in tests with a mock HTTP client).
  final bool refreshFlagsOnExperimentalToggle;

  @override
  Widget build(BuildContext context) {
    final themeMode = useListenableSelector(
        settings.themeMode, () => settings.themeMode.value);
    final themeColor = useListenableSelector(
        settings.themeColor, () => settings.themeColor.value);
    final keyWidth =
        useListenableSelector(settings.keyWidth, () => settings.keyWidth.value);
    final invertKeys = useListenableSelector(
        settings.invertKeys, () => settings.invertKeys.value);
    final keyLabel = useListenableSelector(
        settings.keyLabels, () => settings.keyLabels.value);
    final haptics =
        useListenableSelector(settings.haptics, () => settings.haptics.value);
    final disableScroll = useListenableSelector(
        settings.disableScroll, () => settings.disableScroll.value);
    final currentLocale =
        useListenableSelector(settings.locale, () => settings.locale.value);
    final enableTelemetry = useListenableSelector(
      settings.enableTelemetry,
      () => settings.enableTelemetry.value,
    );

    final telemetry = observability?.telemetry;
    final shouldRefreshExperimentalFlags = refreshFlagsOnExperimentalToggle ||
        kPocketPianoTelemetryAppKey.isNotEmpty;

    useEffect(() {
      if (!kIsWeb && !kIsWasm && telemetry != null) {
        PianoAnalytics.trackUpgradePrompt(
          UpsellStage.shown,
          triggerFeature: 'web_companion',
          planTier: 'free',
          screen: 'settings',
          telemetry: telemetry,
        );
      }
      return null;
    }, [telemetry]);

    final shadTheme = ShadTheme.of(context);

    return Scaffold(
      backgroundColor: shadTheme.colorScheme.background,
      appBar: AppBar(
        backgroundColor: shadTheme.colorScheme.background,
        elevation: 0,
        leading: ShadButton.ghost(
          child: const Icon(LucideIcons.arrowLeft),
          onPressed: () {
            telemetry?.recordInteraction(
              'settings.back.tap',
              inputMethod: InputMethod.touch,
            );
            context.pop();
          },
        ),
        title: Text(
          context.locale.settings,
          style: shadTheme.textTheme.h4,
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Theme Section
              _SectionHeader(title: context.locale.themeBrightness),
              _ThemeItem(
                label: context.locale.themeBrightnessSystem,
                icon: LucideIcons.sunMoon,
                isSelected: themeMode == ThemeMode.system,
                onPressed: () {
                  settings.themeMode.value = ThemeMode.system;
                  telemetry?.recordInteraction(
                    'settings.theme_mode.select',
                    inputMethod: InputMethod.touch,
                    attributes: {'mode': ThemeMode.system.name},
                  );
                  telemetry?.trackFeature(
                    'theme_mode',
                    category: 'appearance',
                    screen: 'settings',
                    properties: {'mode': ThemeMode.system.name},
                  );
                },
              ),
              _ThemeItem(
                label: context.locale.themeBrightnessLight,
                icon: LucideIcons.sun,
                isSelected: themeMode == ThemeMode.light,
                onPressed: () {
                  settings.themeMode.value = ThemeMode.light;
                  telemetry?.recordInteraction(
                    'settings.theme_mode.select',
                    inputMethod: InputMethod.touch,
                    attributes: {'mode': ThemeMode.light.name},
                  );
                  telemetry?.trackFeature(
                    'theme_mode',
                    category: 'appearance',
                    screen: 'settings',
                    properties: {'mode': ThemeMode.light.name},
                  );
                },
              ),
              _ThemeItem(
                label: context.locale.themeBrightnessDark,
                icon: LucideIcons.moon,
                isSelected: themeMode == ThemeMode.dark,
                onPressed: () {
                  settings.themeMode.value = ThemeMode.dark;
                  telemetry?.recordInteraction(
                    'settings.theme_mode.select',
                    inputMethod: InputMethod.touch,
                    attributes: {'mode': ThemeMode.dark.name},
                  );
                  telemetry?.trackFeature(
                    'theme_mode',
                    category: 'appearance',
                    screen: 'settings',
                    properties: {'mode': ThemeMode.dark.name},
                  );
                },
              ),
              const SizedBox(height: 24),

              // Color Section
              _SectionHeader(title: context.locale.themeColor),
              ColorPicker(
                color: themeColor,
                onColorChanged: (value) {
                  settings.themeColor.value = value;
                  telemetry?.recordInteraction(
                    'settings.theme_color.select',
                    inputMethod: InputMethod.touch,
                  );
                  telemetry?.trackFeature(
                    'theme_color',
                    category: 'appearance',
                    screen: 'settings',
                  );
                },
                label: context.locale.themeColor,
              ),
              const SizedBox(height: 24),

              // Keyboard Section
              _SectionHeader(title: context.locale.keySettings),
              Text(context.locale.keyWidth, style: shadTheme.textTheme.muted),
              const SizedBox(height: 8),
              ShadSlider(
                initialValue: keyWidth,
                min: 50,
                max: 200,
                onChanged: (value) {
                  settings.keyWidth.value = value;
                  telemetry?.recordDebouncedInteraction(
                    'settings.key_width.change',
                    inputMethod: InputMethod.touch,
                    attributes: {'bucket': '${(value ~/ 25) * 25}'},
                  );
                },
              ),
              const SizedBox(height: 8),
              _SettingRow(
                label: context.locale.invertKeys,
                child: ShadSwitch(
                  value: invertKeys,
                  onChanged: (value) {
                    settings.invertKeys.value = value;
                    telemetry?.recordInteraction(
                      'settings.invert_keys.toggle',
                      inputMethod: InputMethod.touch,
                      attributes: {'enabled': value},
                    );
                  },
                ),
              ),
              const SizedBox(height: 24),

              // Advanced Section
              _SectionHeader(title: "Advanced"),
              _SettingRow(
                label: context.locale.keyLabels,
                child: ShadSelect<PitchLabels>(
                  initialValue: keyLabel,
                  onChanged: (value) {
                    if (value != null) {
                      settings.keyLabels.value = value;
                      telemetry?.recordInteraction(
                        'settings.key_labels.select',
                        inputMethod: InputMethod.menu,
                        attributes: {'style': value.name},
                      );
                      telemetry?.trackFeature(
                        'key_labels',
                        category: 'keyboard',
                        screen: 'settings',
                        properties: {'style': value.name},
                      );
                    }
                  },
                  options: [
                    for (final item in PitchLabels.values)
                      ShadOption(
                        value: item,
                        child: Text(item.name.titleCase),
                      ),
                  ],
                  selectedOptionBuilder: (context, value) =>
                      Text(value.name.titleCase),
                ),
              ),
              const SizedBox(height: 8),
              _SettingRow(
                label: context.locale.hapticFeedback,
                child: ShadSwitch(
                  value: haptics,
                  onChanged: (value) {
                    settings.haptics.value = value;
                    telemetry?.recordInteraction(
                      'settings.haptics.toggle',
                      inputMethod: InputMethod.touch,
                      attributes: {'enabled': value},
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              _SettingRow(
                label: context.locale.disableScroll,
                child: ShadSwitch(
                  value: disableScroll,
                  onChanged: (value) {
                    settings.disableScroll.value = value;
                    telemetry?.recordInteraction(
                      'settings.disable_scroll.toggle',
                      inputMethod: InputMethod.touch,
                      attributes: {'enabled': value},
                    );
                  },
                ),
              ),
              const SizedBox(height: 24),

              // Language Section
              _SectionHeader(title: context.locale.language),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final locale in AppLocalizations.supportedLocales)
                    ShadButton.outline(
                      onPressed:
                          currentLocale?.languageCode == locale.languageCode
                              ? null
                              : () {
                                  settings.locale.value = locale;
                                  telemetry?.recordInteraction(
                                    'settings.locale.select',
                                    inputMethod: InputMethod.touch,
                                    attributes: {'locale': locale.languageCode},
                                  );
                                  telemetry?.trackFeature(
                                    'locale_select',
                                    category: 'localization',
                                    screen: 'settings',
                                    properties: {'locale': locale.languageCode},
                                  );
                                },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          locale.flag,
                          const SizedBox(width: 8),
                          Text(locale.description(context)),
                        ],
                      ),
                    ),
                ],
              ),
              if (currentLocale != null) ...[
                const SizedBox(height: 12),
                ShadButton.ghost(
                  onPressed: () {
                    settings.locale.value = null;
                    telemetry?.recordInteraction(
                      'settings.locale.reset',
                      inputMethod: InputMethod.touch,
                      isUndo: true,
                    );
                  },
                  child: Text(context.locale.resetToDefault),
                ),
              ],
              const SizedBox(height: 24),

              // Diagnostics & Privacy Section
              const _SectionHeader(title: 'Diagnostics & Privacy'),
              if (observability != null)
                TelemetryPrivacySection(
                  telemetry: observability!.telemetry,
                  logging: observability!.logging,
                  onExportLogs: (sanitizedLogs) async {
                    await PianoAnalytics.runExportOrShare(
                      workflowStep: 'diagnostics_logs_export',
                      channel: 'clipboard',
                      contentType: 'sanitized_logs',
                      screen: 'settings',
                      telemetry: observability!.telemetry,
                      action: () async {
                        await Clipboard.setData(
                          ClipboardData(text: sanitizedLogs),
                        );
                        return true;
                      },
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(
                          content: Text('Sanitized logs copied'),
                        ),
                      );
                    }
                  },
                  showDeviceId: true,
                  tileBuilder: (context, data) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(child: Text(data.title)),
                            const SizedBox(width: 12),
                            ShadSwitch(
                              key: const ValueKey('telemetry_opt_out_switch'),
                              value: data.value,
                              onChanged: (value) {
                                settings.enableTelemetry.value = value;
                                data.onChanged(value);
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(data.subtitle, style: shadTheme.textTheme.muted),
                      ],
                    ),
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SettingRow(
                      label: 'Send anonymous diagnostics & crash reports',
                      child: ShadSwitch(
                        key: const ValueKey('telemetry_opt_out_switch'),
                        value: enableTelemetry,
                        onChanged: (value) =>
                            settings.enableTelemetry.value = value,
                      ),
                    ),
                    Text(
                      'No cross-app tracking. Turning this off immediately '
                      'deletes any diagnostics waiting to be sent.',
                      style: shadTheme.textTheme.muted,
                    ),
                  ],
                ),
              const SizedBox(height: 12),
              const _LinkItem(
                key: ValueKey('privacy_policy_link'),
                label: 'Privacy Policy',
                icon: LucideIcons.shieldCheck,
                url: 'https://pocketpiano.app/privacy-policy',
              ),
              const SizedBox(height: 24),

              // Experimental Features Section
              if (observability != null) ...[
                const _SectionHeader(title: 'Experimental Features'),
                ExperimentalFeaturesSection(
                  flags: observability!.flags,
                  telemetry: observability!.telemetry.client,
                  showBetaInviteCodeInput: true,
                  showHeader: false,
                  tileBuilder: (context, entry, onChanged) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(child: Text(entry.title)),
                            const SizedBox(width: 12),
                            ShadSwitch(
                              key: ValueKey('experimental_flag_${entry.key}'),
                              value: entry.isEnabled,
                              onChanged: (value) {
                                onChanged(value);
                                if (shouldRefreshExperimentalFlags) {
                                  unawaited(observability!.flags.refresh());
                                }
                              },
                            ),
                          ],
                        ),
                        if (entry.description.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            entry.description,
                            style: shadTheme.textTheme.muted,
                          ),
                        ],
                      ],
                    ),
                  ),
                  buttonBuilder: (context, label, onPressed) =>
                      ShadButton.outline(
                    onPressed: onPressed,
                    child: Text(label),
                  ),
                ),
                const SizedBox(height: 24),
              ],

              // Community & Support Section
              const _SectionHeader(title: 'Community & Support'),
              const _LinkItem(
                label: 'Community Forum',
                icon: LucideIcons.messageSquare,
                url: 'https://forum.rodydavis.dev/c/the-pocket-piano/24',
              ),
              const _LinkItem(
                label: 'Issues & Bugs',
                icon: LucideIcons.bug,
                url:
                    'https://forum.rodydavis.dev/c/the-pocket-piano/issues-bugs/25',
              ),
              const _LinkItem(
                label: 'Feature Requests',
                icon: LucideIcons.lightbulb,
                url:
                    'https://forum.rodydavis.dev/c/the-pocket-piano/feature-requests/26',
              ),
              const _LinkItem(
                label: 'Help & Questions',
                icon: LucideIcons.circleHelp,
                url:
                    'https://forum.rodydavis.dev/c/the-pocket-piano/help-questions/27',
              ),
              const _LinkItem(
                label: 'Service Status',
                icon: LucideIcons.activity,
                url: 'https://status.pocketpiano.app',
              ),
              const SizedBox(height: 32),

              // About Section (Premium Design)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  color: shadTheme.colorScheme.muted.withValues(alpha: 0.1),
                ),
                child: Column(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: shadTheme.colorScheme.foreground
                                .withValues(alpha: 0.1),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: Image.asset(
                          'web/icons/Icon-192.png',
                          width: 96,
                          height: 96,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      context.locale.title,
                      style: shadTheme.textTheme.h3,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${context.locale.version} $packageVersion',
                      style: shadTheme.textTheme.muted,
                    ),
                    if (!kIsWeb && !kIsWasm) ...[
                      const SizedBox(height: 24),
                      ShadButton.secondary(
                        onPressed: () async {
                          PianoAnalytics.trackUpgradePrompt(
                            UpsellStage.clicked,
                            triggerFeature: 'web_companion',
                            planTier: 'free',
                            screen: 'settings',
                            telemetry: telemetry,
                          );
                          Future<bool> openWeb() async {
                            final url = Uri.parse('https://pocketpiano.app');
                            if (await canLaunchUrl(url)) {
                              return launchUrl(url);
                            }
                            return false;
                          }

                          final launched = telemetry != null
                              ? await telemetry.traceAction(
                                  'settings.web_version.open',
                                  openWeb,
                                  category: 'navigation',
                                  screen: 'settings',
                                )
                              : await openWeb();
                          if (launched) {
                            PianoAnalytics.trackUpgradePrompt(
                              UpsellStage.converted,
                              triggerFeature: 'web_companion',
                              planTier: 'free',
                              screen: 'settings',
                              telemetry: telemetry,
                            );
                          }
                        },
                        child: Text(context.locale.webVersion),
                      ),
                    ],
                    const SizedBox(height: 12),
                    ShadButton.outline(
                      onPressed: () {
                        telemetry?.recordInteraction(
                          'settings.licenses.open',
                          inputMethod: InputMethod.touch,
                        );
                        showLicensePage(
                          context: context,
                          applicationName: context.locale.title,
                          applicationVersion: packageVersion,
                        );
                      },
                      child: Text(context.locale.showLicenses),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Text(
        title,
        style: ShadTheme.of(context)
            .textTheme
            .large
            .copyWith(fontWeight: FontWeight.bold),
      ),
    );
  }
}

class _ThemeItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onPressed;

  const _ThemeItem({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: ShadButton.outline(
        onPressed: onPressed,
        mainAxisAlignment: MainAxisAlignment.start,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16),
                const SizedBox(width: 12),
                Text(label),
              ],
            ),
            if (isSelected) const Icon(LucideIcons.check, size: 16),
          ],
        ),
      ),
    );
  }
}

class _LinkItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final String url;

  const _LinkItem({
    super.key,
    required this.label,
    required this.icon,
    required this.url,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: ShadButton.outline(
        onPressed: () async {
          ObservabilityFlutter.instance?.telemetry.recordInteraction(
            'settings.link.open',
            inputMethod: InputMethod.touch,
            attributes: {'label': label},
          );
          await ObservabilityFlutter.traceAction(
            'settings.external_link.open',
            () async {
              final uri = Uri.parse(url);
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
            category: 'navigation',
            screen: 'settings',
            properties: {'label': label},
          );
        },
        mainAxisAlignment: MainAxisAlignment.start,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16),
                const SizedBox(width: 12),
                Text(label),
              ],
            ),
            const Icon(LucideIcons.externalLink, size: 16),
          ],
        ),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          child,
        ],
      ),
    );
  }
}

extension on Locale {
  String description(BuildContext context) {
    switch (languageCode) {
      case 'en':
        return context.locale.languageEn;
      case 'es':
        return context.locale.languageEs;
      case 'de':
        return context.locale.languageDe;
      case 'fr':
        return context.locale.languageFr;
      case 'ja':
        return context.locale.languageJa;
      case 'ko':
        return context.locale.languageKo;
      case 'zh':
        return context.locale.languageZh;
      case 'ru':
        return context.locale.languageRu;
      default:
    }
    return 'Unknown';
  }

  Widget get flag {
    String? code;
    switch (languageCode) {
      case 'ja':
        code = 'jp';
      case 'en':
        code = 'us';
      case 'ko':
        code = 'kr';
      case 'zh':
        code = 'cn';
      case 'ru':
        code = 'ru';
      default:
    }
    if (code != null) {
      return CountryFlag.fromCountryCode(
        code,
        height: 16,
        width: 24,
        shape: const RoundedRectangle(2),
      );
    }
    return CountryFlag.fromLanguageCode(
      languageCode.toUpperCase(),
      height: 16,
      width: 24,
      shape: const RoundedRectangle(2),
    );
  }
}
