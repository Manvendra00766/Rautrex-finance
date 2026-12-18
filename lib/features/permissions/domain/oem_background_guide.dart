/// Device OEM family mapped from Android `Build.MANUFACTURER` for
/// background-execution and autostart instructions.
enum OemFamily {
  xiaomi,
  oppoFamily,
  vivo,
  huawei,
  samsung,
  generic,
}

/// Brand-specific guidance shown during the background-running onboarding step.
class OemBackgroundGuide {
  final OemFamily family;
  final String brandLabel;
  final String title;
  final String summary;
  final List<String> steps;
  final String settingsButtonLabel;
  final bool isGeneric;

  const OemBackgroundGuide({
    required this.family,
    required this.brandLabel,
    required this.title,
    required this.summary,
    required this.steps,
    required this.settingsButtonLabel,
    this.isGeneric = false,
  });

  /// Maps Android `Build.MANUFACTURER` (case-insensitive) to brand-specific
  /// autostart and background-running steps.
  static OemBackgroundGuide forManufacturer(String manufacturer) {
    final norm = manufacturer.trim().toLowerCase();

    if (norm.contains('xiaomi') ||
        norm.contains('redmi') ||
        norm.contains('poco')) {
      return const OemBackgroundGuide(
        family: OemFamily.xiaomi,
        brandLabel: 'Xiaomi / Redmi / Poco',
        title: 'Keep Rautrex Alive on MIUI / HyperOS',
        summary:
            'Xiaomi devices pause background SMS & notification listeners unless Autostart and battery rules are adjusted.',
        steps: [
          'Turn Autostart ON for Rautrex.',
          'Set Battery saver to "No restrictions".',
          'Open Recents and lock Rautrex so it is not cleared.',
        ],
        settingsButtonLabel: 'Open Autostart Settings',
      );
    }

    if (norm.contains('oppo') ||
        norm.contains('realme') ||
        norm.contains('oneplus')) {
      return const OemBackgroundGuide(
        family: OemFamily.oppoFamily,
        brandLabel: 'Oppo / Realme / OnePlus',
        title: 'Allow Background Activity',
        summary:
            'ColorOS / OxygenOS requires Autostart and Battery set to "Don\'t optimize" for closed-app capture.',
        steps: [
          'Allow Autostart / Auto-launch for Rautrex.',
          'Set Battery usage to "Don\'t optimize" / Allow background activity.',
        ],
        settingsButtonLabel: 'Open Background Settings',
      );
    }

    if (norm.contains('vivo') || norm.contains('iqoo')) {
      return const OemBackgroundGuide(
        family: OemFamily.vivo,
        brandLabel: 'Vivo',
        title: 'Allow Background Power on Vivo',
        summary:
            'FuntouchOS / OriginOS stops background listeners unless high background power and autostart are allowed.',
        steps: [
          'Enable "High background power consumption" or Unrestricted battery.',
          'Allow Autostart for Rautrex.',
          'Lock Rautrex in Recents if available.',
        ],
        settingsButtonLabel: 'Open Background Settings',
      );
    }

    if (norm.contains('huawei') || norm.contains('honor')) {
      return const OemBackgroundGuide(
        family: OemFamily.huawei,
        brandLabel: 'Huawei / Honor',
        title: 'Enable Manual App Launch',
        summary:
            'EMUI / MagicOS restricts receivers when App launch is managed automatically.',
        steps: [
          'Open App launch settings and turn OFF "Manage automatically".',
          'Enable Auto-launch, Secondary launch, and Run in background.',
          'Turn OFF battery optimization for Rautrex.',
        ],
        settingsButtonLabel: 'Open App Launch Settings',
      );
    }

    if (norm.contains('samsung')) {
      return const OemBackgroundGuide(
        family: OemFamily.samsung,
        brandLabel: 'Samsung',
        title: 'Prevent Sleeping Apps on One UI',
        summary:
            'One UI puts infrequently opened apps to sleep, delaying SMS and notification listeners.',
        steps: [
          'Remove Rautrex from "Sleeping apps" and "Deep sleeping apps".',
          'Set Battery usage for Rautrex to "Unrestricted".',
        ],
        settingsButtonLabel: 'Open Battery Settings',
      );
    }

    return const OemBackgroundGuide(
      family: OemFamily.generic,
      brandLabel: 'Android',
      title: 'Background Running',
      summary:
          'Make sure Android is allowed to run Rautrex in the background without battery limits.',
      steps: [
        'Open App info and confirm Battery usage is set to Unrestricted.',
      ],
      settingsButtonLabel: 'Open App Info',
      isGeneric: true,
    );
  }
}
