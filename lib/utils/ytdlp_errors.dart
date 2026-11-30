import '../l10n/strings_ar.dart';

/// يحوّل رسائل الخطأ الخام القادمة من yt-dlp / الطبقة الأصلية
/// (عادة إنجليزية تقنية) إلى رسائل عربية مفهومة للمستخدم.
///
/// القواعد:
/// - الرسالة الفارغة أو null ← خطأ عام.
/// - الرسالة التي تحتوي حروفًا عربية تُمرَّر كما هي (رسائلنا العربية
///   من `YtdlpService` أو من أحداث سابقة لا تُترجم مرتين).
/// - غير ذلك تُطابَق بالكلمات المفتاحية الإنجليزية الشائعة في مخرجات
///   yt-dlp، وأي رسالة بلا تطابق تُمرَّر كما هي (أفضل من إخفائها
///   خلف "خطأ غير متوقع").
String mapYtdlpError(String? raw) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return StringsAr.errorUnknown;
  // رسالة عربية أصلًا — لا تُترجم.
  if (RegExp(r'[\u0600-\u06FF]').hasMatch(text)) return text;

  final lower = text.toLowerCase();

  // المحرك غير جاهز (كود الخطأ من الجسر).
  if (lower.contains('engine_not_ready') ||
      lower.contains('engine is not initialized')) {
    return StringsAr.errorEngineNotReady;
  }
  // محتوى خاص / يتطلب تسجيل دخول.
  if (lower.contains('private') ||
      lower.contains('login') ||
      lower.contains('log in') ||
      lower.contains('sign in') ||
      lower.contains('cookies') ||
      lower.contains('requires authentication') ||
      lower.contains('authentication required') ||
      lower.contains('this video is only available') ||
      lower.contains('join this channel') ||
      lower.contains('members-only')) {
    return StringsAr.errorPrivateContent;
  }
  // رابط/وسائط غير مدعومة أو غير موجودة.
  if (lower.contains('unsupported url') ||
      lower.contains('no video formats') ||
      lower.contains('no media') ||
      lower.contains('no video') ||
      lower.contains('no suitable') ||
      lower.contains('video unavailable') ||
      lower.contains('not found') ||
      lower.contains('removed') ||
      lower.contains('unable to extract')) {
    return StringsAr.errorNoMediaFound;
  }
  // الصيغة المطلوبة غير متاحة.
  if (lower.contains('requested format is not available') ||
      lower.contains('format is not available')) {
    return StringsAr.errorFormatUnavailable;
  }
  // حظر جغرافي.
  if (lower.contains('not available in your country') ||
      lower.contains('blocked in your country') ||
      lower.contains('geo') ||
      lower.contains('country') ||
      lower.contains('region')) {
    return StringsAr.errorGeoBlocked;
  }
  // أداة yt-dlp قديمة.
  if (lower.contains('outdated') ||
      lower.contains('please update') ||
      lower.contains('update yt-dlp') ||
      lower.contains('yt-dlp is out of date') ||
      lower.contains('new version of yt-dlp')) {
    return StringsAr.errorYtdlpOutdated;
  }
  // مشاكل شبكة.
  if (lower.contains('network') ||
      lower.contains('connection') ||
      lower.contains('timed out') ||
      lower.contains('timeout') ||
      lower.contains('name resolution') ||
      lower.contains('temporary failure') ||
      lower.contains('unable to connect') ||
      lower.contains('failed to establish') ||
      lower.contains('ssl') ||
      lower.contains('errno')) {
    return StringsAr.errorNetwork;
  }
  // بلا تطابق: تُمرَّر الرسالة الأصلية كما هي.
  return text;
}

/// هل الخطأ الخام عابر (شبكة/خادم مثقل) يستحق إعادة محاولة تلقائية؟
///
/// القاعدة متحفظة عمدًا (المرحلة 5): الأخطاء الدائمة — محتوى خاص،
/// حظر جغرافي، صيغة غير متاحة، رابط بلا وسائط، أداة قديمة — لا تُعاد
/// تلقائيًا أبدًا، والرسائل المجهولة لا تُعاد أيضًا (المستخدم يعيدها
/// يدويًا من زر إعادة المحاولة). الرسالة العربية المترجمة لخطأ شبكة
/// تُعامل كعابرة؛ أي رسالة عربية أخرى لا تُعاد.
bool isTransientError(String? raw) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return false;
  // رسالة عربية: عابرة فقط إن كانت رسالة الشبكة المترجمة نفسها.
  if (RegExp(r'[\u0600-\u06FF]').hasMatch(text)) {
    return text == StringsAr.errorNetwork;
  }
  final lower = text.toLowerCase();
  const networkKeywords = <String>[
    'network',
    'connection',
    'timed out',
    'timeout',
    'name resolution',
    'temporary failure',
    'unable to connect',
    'failed to establish',
    'unreachable',
    'no route to host',
    'eof occurred',
    'connection reset',
    'broken pipe',
    'ssl',
    'errno',
  ];
  if (networkKeywords.any(lower.contains)) return true;
  // حدّ الطلبات وأخطاء الخادم 5xx — عابرة عادةً.
  if (lower.contains('429') || lower.contains('too many requests')) {
    return true;
  }
  if (RegExp(r'http error 5\d\d').hasMatch(lower)) return true;
  if (lower.contains('service unavailable') ||
      lower.contains('bad gateway') ||
      lower.contains('gateway timeout') ||
      lower.contains('gateway time-out')) {
    return true;
  }
  return false;
}
