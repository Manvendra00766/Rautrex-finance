import 'package:flutter/material.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';
import 'package:rautrex_test/core/theme/app_widgets.dart';
import 'package:rautrex_test/features/permissions/domain/oem_background_guide.dart';

/// Instructions-only help screen explaining how to keep background SMS &
/// notification capture reliable on the user's device brand without requesting
/// battery-optimization exemptions.
class BackgroundReliabilityScreen extends StatefulWidget {
  final SmsService smsService;

  const BackgroundReliabilityScreen({
    super.key,
    required this.smsService,
  });

  @override
  State<BackgroundReliabilityScreen> createState() =>
      _BackgroundReliabilityScreenState();
}

class _BackgroundReliabilityScreenState
    extends State<BackgroundReliabilityScreen> {
  String _manufacturer = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadManufacturer();
  }

  Future<void> _loadManufacturer() async {
    String brand = '';
    try {
      brand = await widget.smsService.getDeviceManufacturer();
    } catch (_) {
      brand = '';
    }
    if (!mounted) return;
    setState(() {
      _manufacturer = brand;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    final guide = OemBackgroundGuide.forManufacturer(_manufacturer);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Improve background reliability'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                Text(
                  'KEEP BACKGROUND CAPTURE RELIABLE',
                  style: AppTypography.sectionLabel(context),
                ),
                const SizedBox(height: 10),
                PremiumCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.phonelink_setup_outlined,
                            size: 20,
                            color: c.accent,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              guide.brandLabel,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        guide.summary,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: c.textSecondary,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 14),
                      for (var i = 0; i < guide.steps.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        _NumberedStepRow(
                          number: i + 1,
                          text: guide.steps[i],
                        ),
                      ],
                      if (!guide.isGeneric) ...[
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const Key('reliability_open_oem_settings_button'),
                            onPressed: () =>
                                widget.smsService.openOemBackgroundSettings(),
                            icon: const Icon(Icons.tune_outlined, size: 18),
                            label: Text(guide.settingsButtonLabel),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'ANDROID APP SETTINGS',
                  style: AppTypography.sectionLabel(context),
                ),
                const SizedBox(height: 10),
                PremiumCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _NumberedStepRow(
                        number: 1,
                        text:
                            'Open App info -> Permissions and turn OFF "Pause app activity if unused" so Android does not revoke SMS access.',
                      ),
                      const SizedBox(height: 10),
                      const _NumberedStepRow(
                        number: 2,
                        text:
                            'In Battery optimization settings, find Rautrex and choose "Don\'t optimize" / Unrestricted.',
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          key: const Key('reliability_open_battery_settings_button'),
                          onPressed: () =>
                              widget.smsService.openBatteryOptimizationSettings(),
                          icon: const Icon(Icons.battery_saver_outlined, size: 18),
                          label: const Text('Open Battery & Background Settings'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          key: const Key('reliability_open_app_info_button'),
                          onPressed: () => widget.smsService.openAppSettings(),
                          icon: const Icon(Icons.settings_outlined, size: 18),
                          label: const Text('Open App info'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _NumberedStepRow extends StatelessWidget {
  final int number;
  final String text;

  const _NumberedStepRow({
    required this.number,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.silverLight,
            shape: BoxShape.circle,
          ),
          child: Text(
            '$number',
            style: theme.textTheme.labelSmall?.copyWith(
              color: c.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: c.textPrimary,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}
