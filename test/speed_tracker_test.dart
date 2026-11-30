import 'package:downloader/utils/speed_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DownloadSpeedTracker', () {
    test('عينة واحدة لا تكفي لحساب سرعة', () {
      final tracker = DownloadSpeedTracker();
      final t0 = DateTime(2026, 11, 29, 22, 0, 0);
      expect(tracker.addSample(1000, t0), isNull);
    });

    test('عينتان بفارق ثانية تعطيان السرعة', () {
      final tracker = DownloadSpeedTracker();
      final t0 = DateTime(2026, 11, 29, 22, 0, 0);
      tracker.addSample(0, t0);
      final speed = tracker.addSample(
        1500,
        t0.add(const Duration(seconds: 1)),
      );
      expect(speed, 1500);
    });

    test('المتوسط المتحرك يملّس القفزات', () {
      final tracker = DownloadSpeedTracker();
      final t0 = DateTime(2026, 11, 29, 22, 0, 0);
      tracker.addSample(0, t0);
      tracker.addSample(1000, t0.add(const Duration(seconds: 1)));
      // قفزة مفاجئة في العينة الأخيرة؛ المتوسط فوق النافذة كاملة:
      // (3000 بايت / 2 ث) = 1500 لا 4000.
      final speed = tracker.addSample(3000, t0.add(const Duration(seconds: 2)));
      expect(speed, 1500);
    });

    test('العينات القديمة خارج النافذة تُستبعد', () {
      final tracker = DownloadSpeedTracker();
      final t0 = DateTime(2026, 11, 29, 22, 0, 0);
      tracker.addSample(0, t0);
      tracker.addSample(1000, t0.add(const Duration(seconds: 1)));
      // بعد 12 ثانية سقطت العينتان من نافذة 10 ثوانٍ — عينة واحدة
      // متبقية فلا سرعة.
      final speed = tracker.addSample(
        13000,
        t0.add(const Duration(seconds: 12)),
      );
      expect(speed, isNull);
    });

    test('تراجع البايتات لا يعطي سرعة سالبة', () {
      final tracker = DownloadSpeedTracker();
      final t0 = DateTime(2026, 11, 29, 22, 0, 0);
      tracker.addSample(5000, t0);
      final speed = tracker.addSample(
        4000,
        t0.add(const Duration(seconds: 2)),
      );
      expect(speed, isNull);
    });

    test('فارق زمني أقل من الحد الأدنى لا يحسب سرعة', () {
      final tracker = DownloadSpeedTracker();
      final t0 = DateTime(2026, 11, 29, 22, 0, 0);
      tracker.addSample(0, t0);
      final speed = tracker.addSample(
        1000,
        t0.add(const Duration(milliseconds: 500)),
      );
      expect(speed, isNull);
    });
  });

  group('DownloadSpeedTracker.etaSeconds', () {
    test('يحسب الوقت المتبقي من السرعة', () {
      expect(
        DownloadSpeedTracker.etaSeconds(
          totalBytes: 10000,
          downloadedBytes: 4000,
          speedBytesPerSec: 1000,
        ),
        6,
      );
    });

    test('يعيد null عند غياب أي مدخل', () {
      expect(
        DownloadSpeedTracker.etaSeconds(
          totalBytes: null,
          downloadedBytes: 4000,
          speedBytesPerSec: 1000,
        ),
        isNull,
      );
      expect(
        DownloadSpeedTracker.etaSeconds(
          totalBytes: 10000,
          downloadedBytes: 4000,
          speedBytesPerSec: 0,
        ),
        isNull,
      );
    });

    test('ملف مكتمل يعيد صفرًا', () {
      expect(
        DownloadSpeedTracker.etaSeconds(
          totalBytes: 10000,
          downloadedBytes: 10000,
          speedBytesPerSec: 1000,
        ),
        0,
      );
    });
  });
}
