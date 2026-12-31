import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cinema_party_app/services/app_update_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AppUpdateService startup dismissal & metadata', () {
    AppUpdateInfo buildInfo(String version, {bool hasUpdate = true}) {
      return AppUpdateInfo(
        latestVersion: version,
        latestBuild: 10,
        apkUrl: 'https://example.com/app-arm64-v8a-release.apk',
        notes: 'تحديث جديد',
        hasUpdate: hasUpdate,
        apkSizeBytes: 45903515,
      );
    }

    test('prompts on first sight, stays dismissed for same version, re-triggers on newer version', () async {
      final svc = AppUpdateService();
      final v10 = buildInfo('1.0.10');

      // قبل التجاهل: يجب إظهار التنبيه
      expect(await svc.shouldPromptForUpdate(v10), isTrue);

      // بعد الضغط على "لاحقاً" للإصدار 1.0.10: لا يُعاد إظهاره لنفس الإصدار
      await svc.dismissVersion('v1.0.10');
      expect(await svc.getDismissedVersion(), '1.0.10');
      expect(await svc.shouldPromptForUpdate(v10), isFalse);

      // عند صدور إصدار أقدم أو مساوٍ: يبقى متجاهلاً
      expect(await svc.shouldPromptForUpdate(buildInfo('1.0.9')), isFalse);

      // عند صدور إصدار أحدث (> 1.0.10): يُعاد إظهار التنبيه تلقائياً
      expect(await svc.shouldPromptForUpdate(buildInfo('1.0.11')), isTrue);
      expect(await svc.shouldPromptForUpdate(buildInfo('1.1.0')), isTrue);
    });

    test('never prompts when hasUpdate is false', () {
      final info = buildInfo('1.0.10', hasUpdate: false);
      expect(
        AppUpdateService.shouldShowStartupPrompt(info: info, dismissedVersion: null),
        isFalse,
      );
    });

    test('extracts SHA-256 checksum from release notes and formats APK size', () {
      const sampleHash =
          '37B593F2EC8410649FAE248F17FD43205B610F473D590D0BE627EFB3F5E18F0B';
      final notes = '### Checksum\n`SHA-256: $sampleHash`\n';
      expect(AppUpdateService.extractSha256FromNotes(notes), sampleHash);

      final picked = AppUpdateService.selectApkAssetForAbis(
        [
          {
            'name': 'app-arm64-v8a-release.apk',
            'browser_download_url': 'https://example.com/arm64.apk',
            'size': 45903515,
          }
        ],
        ['arm64-v8a'],
      );
      expect(picked.url, 'https://example.com/arm64.apk');
      expect(picked.sizeBytes, 45903515);
      expect(buildInfo('1.0.10').formattedApkSize, '43.8 MB');
    });
  });
}
