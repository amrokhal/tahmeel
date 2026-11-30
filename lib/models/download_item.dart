import '../utils/safe_filename.dart';

/// نموذج عنصر تحميل واحد — يُستخدم في شاشة التحميلات والمكتبة وقاعدة البيانات.
///
/// المعرّف `id` هو معرّف عملية yt-dlp (`processId`) نفسه، ليربط أحداث
/// التقدّم القادمة من EventChannel بالعنصر الصحيح.
enum MediaType { video, audio, image }

extension MediaTypeSerialization on MediaType {
  String get value => switch (this) {
    MediaType.video => 'video',
    MediaType.audio => 'audio',
    MediaType.image => 'image',
  };

  static MediaType fromValue(String? value) => switch (value) {
    'audio' => MediaType.audio,
    'image' => MediaType.image,
    _ => MediaType.video,
  };
}

enum DownloadStatus {
  queued,
  downloading,
  paused,
  completed,
  failed,
  cancelled,

  /// فشل بخطأ عابر (شبكة) وستُعاد المحاولة تلقائيًا بعد مهلة.
  /// (المرحلة 5: سياسة إعادة المحاولة مع تراجع تدريجي.)
  retrying,
}

extension DownloadStatusSerialization on DownloadStatus {
  String get value => switch (this) {
    DownloadStatus.queued => 'queued',
    DownloadStatus.downloading => 'downloading',
    DownloadStatus.paused => 'paused',
    DownloadStatus.completed => 'completed',
    DownloadStatus.failed => 'failed',
    DownloadStatus.cancelled => 'cancelled',
    DownloadStatus.retrying => 'retrying',
  };

  static DownloadStatus fromValue(String? value) => switch (value) {
    'downloading' => DownloadStatus.downloading,
    'paused' => DownloadStatus.paused,
    'completed' => DownloadStatus.completed,
    'failed' => DownloadStatus.failed,
    'cancelled' => DownloadStatus.cancelled,
    'retrying' => DownloadStatus.retrying,
    _ => DownloadStatus.queued,
  };

  /// هل العنصر نشط (يظهر في قسم التحميلات النشطة)؟
  bool get isActive =>
      this == DownloadStatus.queued ||
      this == DownloadStatus.downloading ||
      this == DownloadStatus.paused ||
      this == DownloadStatus.retrying;

  /// هل العنصر في حالة نهائية (لا انتقالات بعده)؟
  bool get isTerminal =>
      this == DownloadStatus.completed ||
      this == DownloadStatus.failed ||
      this == DownloadStatus.cancelled;
}

class DownloadItem {
  const DownloadItem({
    required this.id,
    required this.url,
    required this.title,
    required this.platform,
    required this.mediaType,
    required this.formatId,
    this.audioFormat,
    required this.qualityLabel,
    required this.outputPath,
    this.filePath,
    this.thumbnail,
    this.progress = 0,
    this.downloadedBytes,
    this.totalBytes,
    this.speedBytesPerSec,
    this.etaInSeconds,
    this.status = DownloadStatus.queued,
    this.error,
    this.fileSize,
    this.durationSeconds,
    required this.createdAt,
  });

  factory DownloadItem.fromMap(Map<String, Object?> map) {
    return DownloadItem(
      id: map['id'] as String,
      url: map['url'] as String,
      title: map['title'] as String,
      platform: map['platform'] as String? ?? '',
      mediaType: MediaTypeSerialization.fromValue(map['media_type'] as String?),
      formatId: map['format_id'] as String? ?? '',
      audioFormat: map['audio_format'] as String?,
      qualityLabel: map['quality_label'] as String? ?? '',
      outputPath: map['output_path'] as String? ?? '',
      filePath: map['file_path'] as String?,
      thumbnail: map['thumbnail'] as String?,
      progress: (map['progress'] as num?)?.toDouble() ?? 0,
      downloadedBytes: map['downloaded_bytes'] as int?,
      totalBytes: map['total_bytes'] as int?,
      status: DownloadStatusSerialization.fromValue(map['status'] as String?),
      error: map['error'] as String?,
      fileSize: map['file_size'] as int?,
      durationSeconds: (map['duration_seconds'] as num?)?.toDouble(),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at'] as int? ?? 0,
      ),
    );
  }

  final String id;
  final String url;
  final String title;
  final String platform;
  final MediaType mediaType;
  final String formatId;

  /// صيغة استخراج الصوت عبر FFmpeg (مثل `'mp3'`)، أو null بلا تحويل.
  /// تُحفظ ليُعاد تمريرها عند الاستئناف/إعادة المحاولة.
  final String? audioFormat;

  final String qualityLabel;

  /// مسار مجلد الإخراج (الجسر يضيف `/%(title)s.%(ext)s` بنفسه).
  final String outputPath;

  /// المسار النهائي الدقيق للملف كما طبعه yt-dlp
  /// (`--print after_move:filepath`) عند اكتمال التحميل.
  /// null قبل الاكتمال أو إن لم يصل من الجسر.
  final String? filePath;

  final String? thumbnail;

  /// المسار الحقيقي للملف للاستخدام (مشاركة/فتح/حذف/تشغيل):
  /// المسار النهائي الدقيق إن وجد، وإلا التقدير القديم
  /// `outputPath/title` — والعنوان منظَّف بـ `sanitizeFileName`
  /// حتى لا يخرج المسار من مجلد التحميلات أبدًا (عنوان مثل
  /// `../../secret` من JSON خارجي لا يصعد لمجلد أب).
  String get resolvedFilePath {
    if (filePath != null && filePath!.isNotEmpty) return filePath!;
    return '$outputPath/${sanitizeFileName(title)}';
  }

  /// النسبة المئوية 0..100.
  final double progress;
  final int? downloadedBytes;
  final int? totalBytes;

  /// السرعة المقدّرة بالبايت/ثانية (تُحسب من فروقات التقدّم — أحداث
  /// الجسر لا تحمل السرعة مباشرة).
  final int? speedBytesPerSec;
  final int? etaInSeconds;
  final DownloadStatus status;
  final String? error;
  final int? fileSize;

  /// مدة الوسائط بالثواني (من نتيجة تحليل yt-dlp) — تُستخدم لشارة
  /// المدة على بطاقات المكتبة. null إن لم تكن معروفة (مثل الصور).
  final double? durationSeconds;

  final DateTime createdAt;

  DownloadItem copyWith({
    String? id,
    String? url,
    String? title,
    String? platform,
    MediaType? mediaType,
    String? formatId,
    String? audioFormat,
    String? qualityLabel,
    String? outputPath,
    String? filePath,
    String? thumbnail,
    double? progress,
    int? downloadedBytes,
    int? totalBytes,
    int? speedBytesPerSec,
    int? etaInSeconds,
    DownloadStatus? status,
    String? error,

    /// عند true يُمسح الخطأ السابق (copyWith لا يستطيع تمييز null
    /// كقيمة مقصودة عن "لا تغيير" — لذلك نحتاج هذا العلم).
    bool clearError = false,
    int? fileSize,
    double? durationSeconds,
    DateTime? createdAt,
  }) {
    return DownloadItem(
      id: id ?? this.id,
      url: url ?? this.url,
      title: title ?? this.title,
      platform: platform ?? this.platform,
      mediaType: mediaType ?? this.mediaType,
      formatId: formatId ?? this.formatId,
      audioFormat: audioFormat ?? this.audioFormat,
      qualityLabel: qualityLabel ?? this.qualityLabel,
      outputPath: outputPath ?? this.outputPath,
      filePath: filePath ?? this.filePath,
      thumbnail: thumbnail ?? this.thumbnail,
      progress: progress ?? this.progress,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      speedBytesPerSec: speedBytesPerSec ?? this.speedBytesPerSec,
      etaInSeconds: etaInSeconds ?? this.etaInSeconds,
      status: status ?? this.status,
      error: clearError ? null : (error ?? this.error),
      fileSize: fileSize ?? this.fileSize,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() => <String, Object?>{
    'id': id,
    'url': url,
    'title': title,
    'platform': platform,
    'media_type': mediaType.value,
    'format_id': formatId,
    'audio_format': audioFormat,
    'quality_label': qualityLabel,
    'output_path': outputPath,
    'file_path': filePath,
    'thumbnail': thumbnail,
    'progress': progress,
    'downloaded_bytes': downloadedBytes,
    'total_bytes': totalBytes,
    'status': status.value,
    'error': error,
    'file_size': fileSize,
    'duration_seconds': durationSeconds,
    'created_at': createdAt.millisecondsSinceEpoch,
  };
}
