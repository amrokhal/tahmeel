import 'package:downloader/services/clipboard_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('extractUrl', () {
    test('يستخرج رابطًا من نص عادي', () {
      expect(
        ClipboardService.extractUrl(
          'شوف الفيديو ده https://www.tiktok.com/@user/video/123',
        ),
        'https://www.tiktok.com/@user/video/123',
      );
    });

    test('يعيد null لنص بلا رابط', () {
      expect(ClipboardService.extractUrl('سلام عليكم'), isNull);
      expect(ClipboardService.extractUrl(''), isNull);
      expect(ClipboardService.extractUrl(null), isNull);
    });

    test('يرفض نصًا يشبه رابطًا بلا نطاق', () {
      expect(ClipboardService.extractUrl('https://foo'), isNull);
    });

    test('يقبل http أيضًا', () {
      expect(
        ClipboardService.extractUrl('http://example.com/a.mp4'),
        'http://example.com/a.mp4',
      );
    });
  });

  test('isValidLink', () {
    expect(
      ClipboardService.isValidLink('https://www.youtube.com/watch?v=x'),
      isTrue,
    );
    expect(ClipboardService.isValidLink('مش رابط'), isFalse);
  });
}
