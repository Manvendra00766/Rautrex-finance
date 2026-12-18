import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rautrex_test/core/services/sms_service.dart';
import 'package:rautrex_test/features/permissions/data/onboarding_service.dart';
import 'package:rautrex_test/features/permissions/domain/oem_background_guide.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OemBackgroundGuide.forManufacturer', () {
    test('maps Xiaomi, Redmi, and Poco variants to OemFamily.xiaomi', () {
      for (final brand in ['Xiaomi', 'redmi', 'POCO']) {
        final guide = OemBackgroundGuide.forManufacturer(brand);
        expect(guide.family, OemFamily.xiaomi);
        expect(guide.brandLabel, 'Xiaomi / Redmi / Poco');
        expect(guide.steps.any((s) => s.contains('Autostart')), isTrue);
        expect(guide.isGeneric, isFalse);
      }
    });

    test('maps Oppo, Realme, and OnePlus to OemFamily.oppoFamily', () {
      for (final brand in ['OPPO', 'realme', 'OnePlus']) {
        final guide = OemBackgroundGuide.forManufacturer(brand);
        expect(guide.family, OemFamily.oppoFamily);
        expect(guide.steps.any((s) => s.contains('Auto-launch')), isTrue);
        expect(guide.isGeneric, isFalse);
      }
    });

    test('maps Vivo and iQOO to OemFamily.vivo', () {
      for (final brand in ['vivo', 'iQOO']) {
        final guide = OemBackgroundGuide.forManufacturer(brand);
        expect(guide.family, OemFamily.vivo);
        expect(
          guide.steps.any((s) => s.contains('High background power')),
          isTrue,
        );
        expect(guide.isGeneric, isFalse);
      }
    });

    test('maps Huawei and Honor to OemFamily.huawei', () {
      for (final brand in ['HUAWEI', 'Honor']) {
        final guide = OemBackgroundGuide.forManufacturer(brand);
        expect(guide.family, OemFamily.huawei);
        expect(
          guide.steps.any((s) => s.contains('Manage automatically')),
          isTrue,
        );
        expect(guide.isGeneric, isFalse);
      }
    });

    test('maps Samsung to OemFamily.samsung', () {
      final guide = OemBackgroundGuide.forManufacturer('samsung');
      expect(guide.family, OemFamily.samsung);
      expect(guide.steps.any((s) => s.contains('Sleeping apps')), isTrue);
      expect(guide.isGeneric, isFalse);
    });

    test('falls back to generic guide for Pixel / Motorola / unknown OEMs', () {
      for (final brand in ['Google', 'motorola', '', 'Nothing']) {
        final guide = OemBackgroundGuide.forManufacturer(brand);
        expect(guide.family, OemFamily.generic);
        expect(guide.isGeneric, isTrue);
        expect(guide.settingsButtonLabel, 'Open App Info');
      }
    });
  });

  group('SmsService OEM MethodChannel bindings', () {
    const channel = MethodChannel('com.rautrex.app/sms_channel');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('forwards OEM methods cleanly', () async {
      final calledMethods = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calledMethods.add(call.method);
        switch (call.method) {
          case 'getDeviceManufacturer':
            return 'Xiaomi';
          case 'openOemBackgroundSettings':
            return true;
          default:
            return null;
        }
      });

      final service = SmsService();
      expect(await service.getDeviceManufacturer(), 'Xiaomi');
      expect(await service.openOemBackgroundSettings(), isTrue);
      expect(calledMethods, [
        'getDeviceManufacturer',
        'openOemBackgroundSettings',
      ]);
    });

    test('returns safe defaults when platform channel throws', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'UNAVAILABLE');
      });

      final service = SmsService();
      expect(await service.getDeviceManufacturer(), '');
      expect(await service.openOemBackgroundSettings(), isFalse);
    });
  });

  group('InMemoryOnboardingService state tracking', () {
    test('tracks step progress, completion, and re-run reset', () async {
      final service = InMemoryOnboardingService();
      expect(await service.isCompleted(), isFalse);
      expect(await service.getLastStep(), 0);

      await service.saveLastStep(4);
      expect(await service.getLastStep(), 4);
      expect(await service.isCompleted(), isFalse);

      await service.markCompleted();
      expect(await service.isCompleted(), isTrue);

      await service.resetForRerun();
      expect(await service.getLastStep(), 0);
    });
  });
}
