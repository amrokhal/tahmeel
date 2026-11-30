import 'package:downloader/l10n/strings_ar.dart';
import 'package:downloader/utils/ytdlp_errors.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('mapYtdlpError', () {
    test('فارغ أو null ← خطأ عام', () {
      expect(mapYtdlpError(null), StringsAr.errorUnknown);
      expect(mapYtdlpError('   '), StringsAr.errorUnknown);
    });

    test('رسالة عربية تُمرَّر كما هي دون ترجمة', () {
      expect(mapYtdlpError('تعذّر تحليل الرابط'), 'تعذّر تحليل الرابط');
      expect(mapYtdlpError('انقطع الاتصال'), 'انقطع الاتصال');
    });

    test('محتوى خاص / يتطلب تسجيل دخول', () {
      expect(
        mapYtdlpError('ERROR: This video is private'),
        StringsAr.errorPrivateContent,
      );
      expect(
        mapYtdlpError('Sign in to confirm your age'),
        StringsAr.errorPrivateContent,
      );
      expect(
        mapYtdlpError('Login required to access this content'),
        StringsAr.errorPrivateContent,
      );
      expect(
        mapYtdlpError('cookies are required'),
        StringsAr.errorPrivateContent,
      );
    });

    test('رابط غير مدعوم / لا وسائط', () {
      expect(
        mapYtdlpError('ERROR: Unsupported URL: https://example.com'),
        StringsAr.errorNoMediaFound,
      );
      expect(
        mapYtdlpError('ERROR: No video formats found!'),
        StringsAr.errorNoMediaFound,
      );
      expect(
        mapYtdlpError('Video unavailable'),
        StringsAr.errorNoMediaFound,
      );
    });

    test('صيغة غير متاحة', () {
      expect(
        mapYtdlpError(
          'ERROR: Requested format is not available for this video',
        ),
        StringsAr.errorFormatUnavailable,
      );
    });

    test('حظر جغرافي', () {
      expect(
        mapYtdlpError(
          'ERROR: This video is not available in your country',
        ),
        StringsAr.errorGeoBlocked,
      );
    });

    test('أداة قديمة', () {
      expect(
        mapYtdlpError('yt-dlp is out of date, please update'),
        StringsAr.errorYtdlpOutdated,
      );
    });

    test('مشاكل شبكة', () {
      expect(
        mapYtdlpError('Connection timed out after 30 seconds'),
        StringsAr.errorNetwork,
      );
      expect(
        mapYtdlpError(
          'URLError: [Errno -2] Name or service not known',
        ),
        StringsAr.errorNetwork,
      );
      expect(
        mapYtdlpError('Unable to connect to the server'),
        StringsAr.errorNetwork,
      );
    });

    test('محرك غير جاهز', () {
      expect(
        mapYtdlpError('ENGINE_NOT_READY'),
        StringsAr.errorEngineNotReady,
      );
    });

    test('رسالة بلا تطابق تُمرَّر كما هي', () {
      expect(
        mapYtdlpError('Some weird failure 42'),
        'Some weird failure 42',
      );
    });
  });
}
