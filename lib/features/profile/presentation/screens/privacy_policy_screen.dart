import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rautrex_test/core/constants/app_constants.dart';
import 'package:rautrex_test/core/theme/app_colors.dart';
import 'package:rautrex_test/core/theme/app_typography.dart';

/// Substitutes policy template placeholders with app constants so both tests
/// and the bundled viewer stay consistent without extra Markdown packages.
String renderPrivacyPolicyText(String rawTemplate) {
  return rawTemplate
      .replaceAll('[DATE]', kPolicyLastUpdated)
      .replaceAll('[EMAIL]', kSupportEmail)
      .replaceAll('[NAME, EMAIL]', kGrievanceOfficer)
      .replaceAll('[URL]', kPrivacyPolicyUrl)
      .replaceAll('[path]', 'Privacy & Data');
}

class PrivacyPolicyScreen extends StatefulWidget {
  final String? policyTextOverride;

  const PrivacyPolicyScreen({super.key, this.policyTextOverride});

  @override
  State<PrivacyPolicyScreen> createState() => _PrivacyPolicyScreenState();
}

class _PrivacyPolicyScreenState extends State<PrivacyPolicyScreen> {
  String? _renderedText;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.policyTextOverride != null) {
      _renderedText = renderPrivacyPolicyText(widget.policyTextOverride!);
    } else {
      _loadPolicyAsset();
    }
  }

  Future<void> _loadPolicyAsset() async {
    try {
      final raw = await rootBundle.loadString('assets/legal/privacy_policy.md');
      if (!mounted) return;
      setState(() {
        _renderedText = renderPrivacyPolicyText(raw);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
      });
    }
  }

  List<_PolicySection> _parseSections(String text) {
    final normalized = text.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) return const <_PolicySection>[];

    final lines = normalized.split('\n');
    final sections = <_PolicySection>[];
    String? currentHeading;
    final currentBody = <String>[];
    final headingPattern = RegExp(r'^\d+\.\s+.+');

    void flush() {
      if (currentHeading != null || currentBody.isNotEmpty) {
        final body = currentBody.join('\n').trim();
        sections.add(_PolicySection(
          heading: currentHeading,
          body: body,
        ));
      }
      currentBody.clear();
    }

    for (final line in lines) {
      final trimmed = line.trimRight();
      if (headingPattern.hasMatch(trimmed)) {
        flush();
        currentHeading = trimmed;
      } else {
        currentBody.add(trimmed);
      }
    }
    flush();
    return sections;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Privacy Policy'),
      ),
      body: SafeArea(
        child: _failed
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Unable to load the bundled privacy policy.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : _renderedText == null
                ? Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.accent,
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: colors.borderHairline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Policy version $kPrivacyPolicyVersion',
                              style: AppTypography.sectionLabel(context),
                            ),
                            const SizedBox(height: 4),
                            SelectableText(
                              kPrivacyPolicyUrl,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: colors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      for (final section in _parseSections(_renderedText!)) ...[
                        if (section.heading != null) ...[
                          Text(
                            section.heading!,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary,
                                ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (section.body.isNotEmpty) ...[
                          SelectableText(
                            section.body,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                  height: 1.5,
                                  color: colors.textPrimary,
                                ),
                          ),
                          const SizedBox(height: 20),
                        ],
                      ],
                    ],
                  ),
      ),
    );
  }
}

class _PolicySection {
  final String? heading;
  final String body;

  const _PolicySection({required this.heading, required this.body});
}
