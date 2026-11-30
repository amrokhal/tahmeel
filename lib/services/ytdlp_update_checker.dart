import '../db/app_database.dart';
import 'ytdlp_service.dart';

/// يفحص توفر تحديث لـ yt-dlp عند بدء التطبيق (المرحلة 7).
///
/// - غير حاجب: أي خطأ (بلا إنترنت، تعذّر GitHub) يعيد false بصمت.
/// - مخنوق: فحص واحد كل 24 ساعة كحد أقصى؛ آخر فحص ناجح يُحفظ في
///   الإعدادات بمفتاح `last_ytdlp_update_check` (ميلي ثانية منذ العصر).
///   عند فشل الفحص نفسه (استثناء) لا يُحفظ الطابع الزمني، فيُعاد
///   الفحص عند التشغيل التالي.
/// - لا يُنزّل شيئًا: الفحص فقط؛ التحديث نفسه يبقى بضغطة المستخدم
///   (زر الإعدادات أو زر "حدّث الآن" في التذكير).
class YtdlpUpdateChecker {
  YtdlpUpdateChecker({
    required this.database,
    required this.ytdlpService,
    this.checkInterval = const Duration(hours: 24),
  });

  /// مفتاح طابع آخر فحص ناجح في جدول الإعدادات.
  static const String lastCheckSettingKey = 'last_ytdlp_update_check';

  final AppDatabase database;
  final YtdlpService ytdlpService;

  /// أقصى تكرار للفحص (افتراضي 24 ساعة؛ قابل للحقن في الاختبارات).
  final Duration checkInterval;

  /// يعيد true فقط عند توفر تحديث فعلًا **و** مرور الفاصل منذ آخر
  /// فحص ناجح. `now` قابل للحقن في الاختبارات.
  Future<bool> maybeCheckForUpdate({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final stored = await database.getSetting(lastCheckSettingKey);
    final lastMillis = int.tryParse(stored ?? '');
    if (lastMillis != null) {
      final last = DateTime.fromMillisecondsSinceEpoch(lastMillis);
      if (current.difference(last) < checkInterval) return false;
    }
    bool available;
    try {
      available = await ytdlpService.checkYtdlpUpdate();
    } catch (_) {
      // الفحص فشل قبل إتمامه — لا يُحفظ الطابع، فيُعاد عند التشغيل التالي.
      return false;
    }
    try {
      await database.setSetting(
        lastCheckSettingKey,
        current.millisecondsSinceEpoch.toString(),
      );
    } catch (_) {
      // حفظ الطابع ثانوي — نتيجة الفحص هي المهمة.
    }
    return available;
  }
}
