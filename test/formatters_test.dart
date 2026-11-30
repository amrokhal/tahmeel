import 'package:downloader/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatBytes', () {
    test('بايتات أقل من 1024', () {
      expect(Formatters.formatBytes(0), '0 B');
      expect(Formatters.formatBytes(512), '512 B');
    });

    test('كيلوبايت وميغابايت وغيغابايت', () {
      expect(Formatters.formatBytes(1536), '1.5 KB');
      expect(Formatters.formatBytes(2 * 1024 * 1024), '2.0 MB');
      expect(Formatters.formatBytes(3 * 1024 * 1024 * 1024), '3.0 GB');
    });

    test('null يعيد نصًا فارغًا', () {
      expect(Formatters.formatBytes(null), '');
    });
  });

  group('formatDuration', () {
    test('ثوانٍ ودقائق وساعات', () {
      expect(Formatters.formatDuration(49.867), '00:50');
      expect(Formatters.formatDuration(125), '02:05');
      expect(Formatters.formatDuration(3725), '1:02:05');
    });

    test('null يعيد نصًا فارغًا', () {
      expect(Formatters.formatDuration(null), '');
    });
  });

  group('formatSpeed', () {
    test('سرعة موجبة', () {
      expect(Formatters.formatSpeed(1536), '1.5 KB/ث');
    });

    test('null أو صفر يعيد نصًا فارغًا', () {
      expect(Formatters.formatSpeed(null), '');
      expect(Formatters.formatSpeed(0), '');
    });
  });

  group('formatEta', () {
    test('ثوانٍ ودقائق وساعات', () {
      expect(Formatters.formatEta(45), '45 ث');
      expect(Formatters.formatEta(200), '3 د 20 ث');
      expect(Formatters.formatEta(3900), '1 س 5 د');
    });

    test('null يعيد نصًا فارغًا', () {
      expect(Formatters.formatEta(null), '');
    });
  });

  test('formatPercent يقص عند 100', () {
    expect(Formatters.formatPercent(45.6), '46%');
    expect(Formatters.formatPercent(150), '100%');
  });
}
