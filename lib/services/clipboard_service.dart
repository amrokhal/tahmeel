import 'package:flutter/services.dart';

/// كشف رابط من الحافظة عند فتح التطبيق.
///
/// آمن للأذونات: أي خطأ من المنصة (مثل تقييد الوصول إلى الحافظة في
/// أندرويد الحديث) يُبتلع ويعيد null — التطبيق يعمل بدونه.
class ClipboardService {
  ClipboardService._();

  /// يعيد أول رابط http(s) في نص الحافظة، أو null إن لم يوجد رابط.
  static Future<String?> readLinkFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      return extractUrl(data?.text);
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// أقصى طول مقبول لرابط: لصق نص ضخم (ميغابايتات) لا يجوز أن يمرَّر
  /// إلى yt-dlp كما هو؛ الروابط الشرعية للمنصات أقصر من هذا بكثير.
  static const int maxUrlLength = 2048;

  /// يستخرج أول رابط http(s) من نص ما (خالصة — قابلة للاختبار).
  static String? extractUrl(String? text) {
    if (text == null) return null;
    final match = RegExp(
      r'https?://[^\s]+',
    ).firstMatch(text.trim());
    if (match == null) return null;
    final candidate = match.group(0)!;
    if (candidate.length > maxUrlLength) return null;
    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.host.isEmpty || !uri.host.contains('.')) {
      return null;
    }
    return candidate;
  }

  /// هل النص رابط صالح؟ (للتحقق قبل التحليل).
  static bool isValidLink(String? text) => extractUrl(text) != null;
}
