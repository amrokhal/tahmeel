import 'dart:async';

import 'package:flutter/services.dart';

import '../models/media_info.dart';

/// خطأ من طبقة yt-dlp الأصلية (Kotlin) أو من تحليل نتيجتها.
class YtdlpException implements Exception {
  const YtdlpException(this.message);

  final String message;

  @override
  String toString() => 'YtdlpException: $message';
}

/// حدث تقدّم تحميل واحد يصل من الطبقة الأصلية عبر EventChannel.
class DownloadProgress {
  const DownloadProgress({
    required this.processId,
    required this.progress,
    this.etaInSeconds,
    this.downloadedBytes,
    this.totalBytes,
    this.status = 'progress',
    this.error,
    this.filePath,
  });

  factory DownloadProgress.fromEvent(Map<Object?, Object?> event) {
    double asDouble(Object? value) {
      if (value is double) return value;
      if (value is int) return value.toDouble();
      return double.tryParse(value.toString()) ?? 0;
    }

    int? asInt(Object? value) {
      if (value == null) return null;
      if (value is int) return value < 0 ? null : value;
      if (value is double) {
        if (!value.isFinite) return null;
        final parsed = value.toInt();
        return parsed < 0 ? null : parsed;
      }
      final parsed = int.tryParse(value.toString());
      return parsed == null || parsed < 0 ? null : parsed;
    }

    // النسبة من الجسر يُفترض أنها 0..100، لكن قيمة NaN أو خارجة
    // عن النطاق ترمي لاحقًا في `(total * progress / 100).round()`
    // (مُثبت باختبار استكشافي) — فتُقصّ هنا إلى نطاق آمن.
    final rawProgress = asDouble(event['progress']);
    final progress = rawProgress.isNaN
        ? 0.0
        : rawProgress.clamp(0, 100).toDouble();

    return DownloadProgress(
      processId: event['processId']?.toString() ?? '',
      progress: progress,
      etaInSeconds: asInt(event['etaInSeconds']),
      downloadedBytes: asInt(event['downloadedBytes']),
      totalBytes: asInt(event['totalBytes']),
      status: event['status']?.toString() ?? 'progress',
      error: event['error']?.toString(),
      filePath: event['filePath']?.toString(),
    );
  }

  /// معرّف العملية (يُستخدم للإلغاء وربط الأحداث بالتحميل الصحيح).
  final String processId;

  /// النسبة المئوية 0..100.
  final double progress;

  /// الوقت المتبقي المقدر بالثواني (قد يكون null).
  final int? etaInSeconds;

  final int? downloadedBytes;
  final int? totalBytes;

  /// حالة الحدث: `progress` أو `completed` أو `failed` أو `cancelled`.
  final String status;

  /// رسالة الخطأ عند الفشل (null في غير ذلك).
  final String? error;

  /// المسار النهائي الدقيق للملف — يصل فقط مع حدث `completed`
  /// (يطبعه yt-dlp عبر `--print after_move:filepath` في الجسر).
  final String? filePath;

  bool get isCompleted => status == 'completed';
  bool get isFailed => status == 'failed';
  bool get isCancelled => status == 'cancelled';

  /// حدث إيقاف مؤقت — يرسله الجسر عندما تُقتل العملية بطلب إيقاف
  /// (وليس إلغاءً): الملف الجزئي باقٍ للاستئناف.
  bool get isPaused => status == 'paused';
}

/// غلاف Dart فوق جسر Kotlin (youtubedl-android) عبر MethodChannel/EventChannel.
///
/// قنوات الاتصال:
/// - MethodChannel `com.tahmeel.downloader/ytdlp`:
///   `getInfo`, `startDownload`, `cancelDownload`, `updateYtdlp`, `isInitialized`.
/// - EventChannel `com.tahmeel.downloader/ytdlp/progress`: أحداث التقدّم.
///
/// ملاحظة: كل العمليات الثقيلة (الاستخراج والتحميل) تعمل في خيوط خلفية
/// في الطبقة الأصلية؛ هذه الطبقة لا تحجب واجهة المستخدم.
class YtdlpService {
  YtdlpService({MethodChannel? methodChannel, EventChannel? eventChannel})
      : _methodChannel =
            methodChannel ??
            const MethodChannel('com.tahmeel.downloader/ytdlp'),
        _eventChannel =
            eventChannel ??
            const EventChannel('com.tahmeel.downloader/ytdlp/progress');

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  /// يُقبل http/https فقط: أي مخطط آخر (مثل `file://` أو
  /// `javascript:`) مرفوض قبل الوصول إلى الجسر — دفاع في العمق،
  /// إذ لا يوجد رابط تحميل شرعي بغير http(s) في هذا التطبيق.
  /// يُستخدم في `getInfo` و`startDownload` معًا.
  static void _requireHttpUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw const YtdlpException('رابط غير صالح');
    }
  }

  /// هل تم تهيئة محرك yt-dlp (Python + yt-dlp) بنجاح؟
  Future<bool> isInitialized() async {
    try {
      final result = await _methodChannel.invokeMethod<bool>('isInitialized');
      return result ?? false;
    } on PlatformException catch (e) {
      throw YtdlpException(e.message ?? 'تعذّر التحقق من حالة المحرك');
    }
  }

  /// يبدأ تهيئة المحرك (استخراج Python + yt-dlp + FFmpeg) في الخلفية
  /// دون انتظار اكتمالها؛ تُستعلم النتيجة عبر [isInitialized].
  /// تُستدعى مرة واحدة بعد أول إطار (من MainShell) حتى يفتح التطبيق
  /// أولًا ثم تُهيَّأ المحرك — التهيئة أثناء الإقلاع كانت تُسقط
  /// التطبيق على بعض الأجهزة (v1.0.1).
  Future<void> initialize() async {
    try {
      await _methodChannel.invokeMethod<void>('initialize');
    } catch (_) {
      // فشل بدء التهيئة (بلا قناة أصلية في الاختبارات، أو خطأ منصة)
      // يُكتشف لاحقًا عبر isInitialized / getInfo؛ لا يُسقط التطبيق.
    }
  }

  /// يحلّل رابطًا ويعيد بيانات الوسائط (عنوان، صورة مصغّرة، مدة، صيغ،
  /// ومدخلات الألبوم إن وجدت). لا يحمّل أي ملف.
  Future<MediaInfo> getInfo(String url) async {
    _requireHttpUrl(url);
    try {
      final raw = await _methodChannel.invokeMethod<String>(
        'getInfo',
        <String, Object>{'url': url},
      );
      if (raw == null || raw.trim().isEmpty) {
        throw const YtdlpException('وصلت نتيجة فارغة من أداة التحليل');
      }
      return MediaInfo.parseDumpJson(raw, sourceUrl: url);
    } on PlatformException catch (e) {
      throw YtdlpException(e.message ?? 'تعذّر تحليل الرابط');
    } on FormatException {
      throw const YtdlpException('تعذّر فهم نتيجة التحليل');
    }
  }

  /// يبدأ تحميلًا بالصيغة المختارة إلى مسار الإخراج.
  ///
  /// يعيد معرّف العملية `processId` الذي يُستخدم للإلغاء وربط أحداث
  /// التقدّم. إن لم يُمرَّر معرّف، يُولَّد واحد من الطابع الزمني.
  /// `formatId` هو معرّف صيغة yt-dlp (مثل "137+140" أو "best")؛
  /// للصور يُمرَّر رابط الصورة المباشر في [url] مع `formatId = 'image'`.
  /// `audioFormat` (مثل `'mp3'`) يطلب استخراج الصوت عبر FFmpeg.
  /// `resume` (المرحلة 5): عند true يضيف الجسر `--continue` فيعيد
  /// التحميل من الملف الجزئي `.part` بدل البدء من الصفر — ويتطلب
  /// قالب الإخراج نفسه (يضمنه الجسر دائمًا).
  Future<String> startDownload({
    required String url,
    required String formatId,
    required String outputPath,
    String? processId,
    String? audioFormat,
    bool resume = false,
  }) async {
    _requireHttpUrl(url);
    final id =
        processId ?? 'dl_${DateTime.now().millisecondsSinceEpoch}';
    final args = <String, Object>{
      'url': url,
      'formatId': formatId,
      'outputPath': outputPath,
      'processId': id,
    };
    if (audioFormat != null) args['audioFormat'] = audioFormat;
    if (resume) args['resume'] = true;
    try {
      await _methodChannel.invokeMethod<void>('startDownload', args);
      return id;
    } on PlatformException catch (e) {
      throw YtdlpException(e.message ?? 'تعذّر بدء التحميل');
    }
  }

  /// يوقف تحميلًا جاريًا مؤقتًا: يقتل العملية الأصلية دون حذف الملف
  /// الجزئي (المرحلة 5)، فيبقى الاستئناف عبر `--continue` ممكنًا.
  /// يرسل الجسر حدث `paused` عبر بث التقدّم.
  Future<void> pauseDownload(String processId) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'pauseDownload',
        <String, Object>{'processId': processId},
      );
    } on PlatformException catch (e) {
      throw YtdlpException(e.message ?? 'تعذّر إيقاف التحميل مؤقتًا');
    }
  }

  /// يحذف الملف الجزئي (`.part` ومشتقاته) لتحميل متوقف/فاشل —
  /// يُستخدم عند إلغاء عنصر متوقف لم تعد له عملية جارية (الجسر يعرف
  /// الملف الجزئي من سجلاته). لا يحذف أي ملف مكتمل.
  Future<void> deletePartial(String processId) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'deletePartial',
        <String, Object>{'processId': processId},
      );
    } on PlatformException catch (e) {
      throw YtdlpException(e.message ?? 'تعذّر حذف الملف الجزئي');
    }
  }

  /// يلغي تحميلًا جاريًا ويحذف ملفه الجزئي (الطبقة الأصلية).
  Future<void> cancelDownload(String processId) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'cancelDownload',
        <String, Object>{'processId': processId},
      );
    } on PlatformException catch (e) {
      throw YtdlpException(e.message ?? 'تعذّر إلغاء التحميل');
    }
  }

  /// يحدّث ثنائية yt-dlp من داخل التطبيق (دون تحديث التطبيق كله).
  /// يعيد true عند نجاح التحديث.
  Future<bool> updateYtdlp() async {
    try {
      final result = await _methodChannel.invokeMethod<bool>('updateYtdlp');
      return result ?? false;
    } on PlatformException catch (e) {
      throw YtdlpException(e.message ?? 'تعذّر تحديث أداة التحميل');
    }
  }

  /// يتحقق فقط مما إذا كان تحديث لـ yt-dlp متاحًا، دون تنزيل أي شيء.
  ///
  /// يعيد true عند توفر إصدار أحدث، وfalse عند غيابه **أو عند أي خطأ**
  /// (بلا إنترنت، تعذّر الوصول إلى GitHub، تعذّر قراءة النسخة) —
  /// الفشل الصامت مقصود: هذا الفحص تذكير لطيف لا يجوز أن يزعج
  /// المستخدم برسائل خطأ. الجسر (Kotlin) يقارن نسخة yt-dlp المدمجة
  /// مع أحدث إصدار على GitHub.
  Future<bool> checkYtdlpUpdate() async {
    try {
      final result = await _methodChannel.invokeMethod<bool>(
        'checkYtdlpUpdate',
      );
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// بث أحداث التقدّم لكل التحميلات الجارية.
  /// يُصفَّى حسب `processId` عند الاستهلاك في طبقة مدير التحميلات.
  Stream<DownloadProgress> get progressStream =>
      _eventChannel.receiveBroadcastStream().map((event) {
        if (event is Map<Object?, Object?>) {
          return DownloadProgress.fromEvent(event);
        }
        return const DownloadProgress(
          processId: '',
          progress: 0,
        );
      });
}
