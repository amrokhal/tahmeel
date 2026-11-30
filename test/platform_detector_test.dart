import 'package:downloader/utils/platform_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('detectPlatform', () {
    test('تيك توك: نطاق رئيسي ومختصر', () {
      expect(
        detectPlatform('https://www.tiktok.com/@u/video/123').id,
        PlatformId.tiktok,
      );
      expect(
        detectPlatform('https://vt.tiktok.com/ZSabc123/').id,
        PlatformId.tiktok,
      );
      expect(
        detectPlatform('https://vm.tiktok.com/ZSabc123/').id,
        PlatformId.tiktok,
      );
      expect(
        detectPlatform('https://www.tiktok.com/@u/video/123').displayName,
        'TikTok',
      );
    });

    test('إنستغرام وفيسبوك', () {
      expect(
        detectPlatform('https://www.instagram.com/p/ABC123/').id,
        PlatformId.instagram,
      );
      expect(
        detectPlatform('https://www.facebook.com/watch?v=1').id,
        PlatformId.facebook,
      );
      expect(
        detectPlatform('https://fb.watch/abc123/').id,
        PlatformId.facebook,
      );
    });

    test('يوتيوب: نطاقات ومختصر youtu.be', () {
      expect(
        detectPlatform('https://www.youtube.com/watch?v=dQw4w9WgXcQ').id,
        PlatformId.youtube,
      );
      expect(
        detectPlatform('https://youtu.be/dQw4w9WgXcQ').id,
        PlatformId.youtube,
      );
      expect(
        detectPlatform('https://music.youtube.com/watch?v=abc').id,
        PlatformId.youtube,
      );
    });

    test('إكس وريديت وبينترست وفيميو وديلي موشن', () {
      expect(detectPlatform('https://x.com/user/status/1').id, PlatformId.x);
      expect(
        detectPlatform('https://twitter.com/user/status/1').id,
        PlatformId.x,
      );
      expect(
        detectPlatform('https://www.reddit.com/r/a/comments/1/').id,
        PlatformId.reddit,
      );
      expect(detectPlatform('https://redd.it/abc').id, PlatformId.reddit);
      expect(
        detectPlatform('https://www.pinterest.com/pin/123/').id,
        PlatformId.pinterest,
      );
      expect(detectPlatform('https://pin.it/abc').id, PlatformId.pinterest);
      expect(detectPlatform('https://vimeo.com/123').id, PlatformId.vimeo);
      expect(
        detectPlatform('https://www.dailymotion.com/video/x123').id,
        PlatformId.dailymotion,
      );
      expect(detectPlatform('https://dai.ly/x123').id, PlatformId.dailymotion);
    });

    test('روابط غير مدعومة ورابط غير صالح', () {
      final unsupported = detectPlatform('https://example.com/video/1');
      expect(unsupported.id, PlatformId.unknown);
      expect(unsupported.isSupported, isFalse);
      expect(detectPlatform('not a url').id, PlatformId.unknown);
      expect(detectPlatform('').id, PlatformId.unknown);
    });

    test('نطاقات فرعية لا تُخطئ في التعرف', () {
      // نطاق ينتهي باسم منصة لكنه ليس المنصة (مثلاً faketiktok.com).
      expect(
        detectPlatform('https://www.faketiktok.com/v/1').id,
        PlatformId.unknown,
      );
      expect(
        detectPlatform('https://m.tiktok.com/@u/video/1').id,
        PlatformId.tiktok,
      );
    });
  });
}
