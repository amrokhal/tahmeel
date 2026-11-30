import 'dart:convert';

/// نماذج بيانات نتائج yt-dlp (`--dump-json`).
///
/// تُبنى هذه النماذج من مخرجات JSON الخام التي تعيدها طبقة Kotlin الأصلية.
/// التصميم يراعي الألبومات منذ البداية (متطلب منذر): رابط بوست إنستغرام
/// فيه كاروسيل صور، أو سلايدشو صور في تيك توك، يعيده yt-dlp كمدخلات
/// متعددة (entries) — كل مدخل عنصر قابل للتحميل بمفرده أو مع الكل.
///
/// أشكال مخرجات yt-dlp المدعومة:
/// 1. كائن JSON واحد (فيديو/صورة واحدة).
/// 2. كائن JSON واحد فيه مفتاح `entries` (قائمة تشغيل / ألبوم).
/// 3. عدة أسطر JSON، كل سطر كائن مستقل (ألبوم يعيده `--dump-json` سطرًا سطرًا).

/// صيغة واحدة متاحة للتحميل (فيديو أو صوت).
class MediaFormat {
  const MediaFormat({
    required this.formatId,
    required this.ext,
    this.height,
    this.width,
    this.filesize,
    this.filesizeApprox,
    this.vcodec,
    this.acodec,
    this.formatNote,
    this.url,
    this.abr,
  });

  factory MediaFormat.fromJson(Map<String, dynamic> json) {
    return MediaFormat(
      formatId: json['format_id']?.toString() ?? '',
      ext: json['ext']?.toString() ?? '',
      height: _asInt(json['height']),
      width: _asInt(json['width']),
      filesize: _asInt(json['filesize']),
      filesizeApprox: _asInt(json['filesize_approx']),
      vcodec: json['vcodec']?.toString(),
      acodec: json['acodec']?.toString(),
      formatNote: json['format_note']?.toString(),
      url: json['url']?.toString(),
      abr: _asInt(json['abr']),
    );
  }

  /// معرّف الصيغة عند yt-dlp (يُمرَّر كما هو لأمر التحميل عبر `-f`).
  final String formatId;
  final String ext;
  final int? height;
  final int? width;
  final int? filesize;
  final int? filesizeApprox;
  final String? vcodec;
  final String? acodec;
  final String? formatNote;
  final String? url;
  final int? abr;

  /// صوت فقط: لا فيديو، وفيه صوت.
  bool get isAudioOnly =>
      (vcodec == null || vcodec == 'none') &&
      acodec != null &&
      acodec != 'none';

  /// فيديو فقط (بدون صوت — يُدمج مع الصوت عبر FFmpeg عند التحميل).
  bool get isVideoOnly =>
      vcodec != null &&
      vcodec != 'none' &&
      (acodec == null || acodec == 'none');

  /// فيديو + صوت معًا في ملف واحد.
  bool get hasVideoAndAudio =>
      vcodec != null &&
      vcodec != 'none' &&
      acodec != null &&
      acodec != 'none';

  /// أفضل تقدير متاح لحجم الملف بالبايت.
  int? get bestFilesize => filesize ?? filesizeApprox;

  /// التسمية المعروضة للمستخدم، مثل "1080p" أو "720p" أو "m4a".
  String get displayLabel {
    if (isAudioOnly) return ext.isEmpty ? 'صوت' : ext;
    if (height != null) return '${height}p';
    return ext.isEmpty ? formatId : ext;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'format_id': formatId,
        'ext': ext,
        if (height != null) 'height': height,
        if (width != null) 'width': width,
        if (filesize != null) 'filesize': filesize,
        if (filesizeApprox != null) 'filesize_approx': filesizeApprox,
        if (vcodec != null) 'vcodec': vcodec,
        if (acodec != null) 'acodec': acodec,
        if (formatNote != null) 'format_note': formatNote,
        if (url != null) 'url': url,
        if (abr != null) 'abr': abr,
      };
}

/// عنصر واحد داخل ألبوم (صورة في كاروسيل إنستغرام، أو صورة/فيديو في
/// سلايدشو تيك توك). كل عنصر قابل للتحميل بمفرده.
class AlbumEntry {
  const AlbumEntry({
    required this.id,
    this.title,
    this.thumbnail,
    this.url,
    this.webpageUrl,
    this.ext,
    this.width,
    this.height,
    this.duration,
    this.formats = const <MediaFormat>[],
  });

  factory AlbumEntry.fromJson(Map<String, dynamic> json) {
    final formatsJson = json['formats'];
    final formats = <MediaFormat>[];
    if (formatsJson is List) {
      for (final item in formatsJson) {
        if (item is Map<String, dynamic>) {
          formats.add(MediaFormat.fromJson(item));
        }
      }
    }
    return AlbumEntry(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString(),
      thumbnail: json['thumbnail']?.toString(),
      // للصور: الرابط المباشر للصورة؛ للفيديو: يُستخدم formats بدلًا منه.
      url: json['url']?.toString(),
      // رابط صفحة المدخل نفسه (لفيديوهات الألبوم) — بدونه يُستخدم
      // رابط الصفحة الأصلية، وقد يفشل تحميل مدخل فيديو من ألبوم.
      webpageUrl: json['webpage_url']?.toString(),
      ext: json['ext']?.toString(),
      width: _asInt(json['width']),
      height: _asInt(json['height']),
      duration: _asDouble(json['duration']),
      formats: formats,
    );
  }

  final String id;
  final String? title;
  final String? thumbnail;
  final String? url;
  final String? webpageUrl;
  final String? ext;
  final int? width;
  final int? height;
  final double? duration;
  final List<MediaFormat> formats;

  /// العنصر صورة (لا مدة ولا صيغ فيديو) — يُحمَّل من رابطه المباشر.
  bool get isImage => duration == null && formats.isEmpty && url != null;

  /// الصورة المصغّرة أو الرابط المباشر للعرض.
  String? get displayImage => thumbnail ?? url;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        if (title != null) 'title': title,
        if (thumbnail != null) 'thumbnail': thumbnail,
        if (url != null) 'url': url,
        if (webpageUrl != null) 'webpage_url': webpageUrl,
        if (ext != null) 'ext': ext,
        if (width != null) 'width': width,
        if (height != null) 'height': height,
        if (duration != null) 'duration': duration,
        'formats': formats.map((f) => f.toJson()).toList(),
      };
}

/// نتيجة تحليل رابط واحد.
class MediaInfo {
  const MediaInfo({
    required this.id,
    required this.sourceUrl,
    this.title,
    this.uploader,
    this.thumbnail,
    this.duration,
    this.extractor,
    this.formats = const <MediaFormat>[],
    this.entries = const <AlbumEntry>[],
  });

  /// يحلّل كائن JSON واحد من `--dump-json`.
  /// إذا كان الكائن نفسه قائمة تشغيل (فيه `entries`) تُملأ [entries].
  factory MediaInfo.fromJson(Map<String, dynamic> json, {String? sourceUrl}) {
    final formatsJson = json['formats'];
    final formats = <MediaFormat>[];
    if (formatsJson is List) {
      for (final item in formatsJson) {
        if (item is Map<String, dynamic>) {
          formats.add(MediaFormat.fromJson(item));
        }
      }
    }
    final entriesJson = json['entries'];
    final entries = <AlbumEntry>[];
    if (entriesJson is List) {
      for (final item in entriesJson) {
        if (item is Map<String, dynamic>) {
          entries.add(AlbumEntry.fromJson(item));
        }
      }
    }
    return MediaInfo(
      id: json['id']?.toString() ?? '',
      sourceUrl: sourceUrl ?? json['webpage_url']?.toString() ?? '',
      title: json['title']?.toString(),
      uploader: json['uploader']?.toString(),
      thumbnail: json['thumbnail']?.toString(),
      duration: _asDouble(json['duration']),
      extractor: json['extractor']?.toString(),
      formats: formats,
      entries: entries,
    );
  }

  /// يحلّل مخرجات `--dump-json` الخام (نص قد يحتوي على سطر JSON واحد
  /// أو عدة أسطر — كل سطر مدخل في الألبوم).
  factory MediaInfo.parseDumpJson(String raw, {required String sourceUrl}) {
    final lines = raw
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      throw const FormatException('empty yt-dlp output');
    }
    if (lines.length == 1) {
      final decoded = _decodeLine(lines.first);
      return MediaInfo.fromJson(decoded, sourceUrl: sourceUrl);
    }
    // عدة أسطر: ألبوم — كل سطر مدخل مستقل.
    final entries = lines
        .map((line) => AlbumEntry.fromJson(_decodeLine(line)))
        .toList();
    final first = _decodeLine(lines.first);
    return MediaInfo(
      id: first['id']?.toString() ?? '',
      sourceUrl: sourceUrl,
      title: first['title']?.toString(),
      uploader: first['uploader']?.toString(),
      thumbnail: first['thumbnail']?.toString(),
      extractor: first['extractor']?.toString(),
      entries: entries,
    );
  }

  final String id;
  final String sourceUrl;
  final String? title;
  final String? uploader;
  final String? thumbnail;
  final double? duration;
  final String? extractor;
  final List<MediaFormat> formats;
  final List<AlbumEntry> entries;

  /// ألبوم/كاروسيل/سلايدشو: فيه مدخلات متعددة.
  bool get isAlbum => entries.isNotEmpty;

  /// اسم المنصة للعرض (من اسم المستخرج)، مثل TikTok أو Instagram.
  String get platformDisplayName {
    final key = (extractor ?? '').toLowerCase();
    if (key.contains('tiktok')) return 'TikTok';
    if (key.contains('instagram')) return 'Instagram';
    if (key.contains('facebook')) return 'Facebook';
    if (key.contains('youtube')) return 'YouTube';
    if (key.contains('twitter') || key == 'x') return 'X';
    if (key.contains('reddit')) return 'Reddit';
    if (key.contains('pinterest')) return 'Pinterest';
    if (key.contains('vimeo')) return 'Vimeo';
    if (key.contains('dailymotion')) return 'Dailymotion';
    return extractor ?? '';
  }

  /// صيغ الفيديو (فيها فيديو)، مرتبة من الأعلى جودة إلى الأدنى.
  /// تُدمج الصيغ المكررة بنفس الارتفاع مع إبقاء الأكبر حجمًا.
  List<MediaFormat> get videoFormats {
    final videos = formats
        .where((f) => !f.isAudioOnly && f.height != null)
        .toList()
      ..sort((a, b) => (b.height ?? 0).compareTo(a.height ?? 0));
    final seenHeights = <int>{};
    final deduped = <MediaFormat>[];
    for (final format in videos) {
      final height = format.height!;
      if (seenHeights.add(height)) deduped.add(format);
    }
    return deduped;
  }

  /// صيغ الصوت فقط، مرتبة من الأعلى معدل بت إلى الأدنى.
  List<MediaFormat> get audioFormats {
    final audios = formats.where((f) => f.isAudioOnly).toList()
      ..sort((a, b) => (b.abr ?? 0).compareTo(a.abr ?? 0));
    return audios;
  }

  /// أفضل صيغة فيديو متاحة (الأعلى ارتفاعًا).
  MediaFormat? get bestVideoFormat =>
      videoFormats.isEmpty ? null : videoFormats.first;

  /// أفضل صيغة صوت متاحة.
  MediaFormat? get bestAudioFormat =>
      audioFormats.isEmpty ? null : audioFormats.first;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'webpage_url': sourceUrl,
        if (title != null) 'title': title,
        if (uploader != null) 'uploader': uploader,
        if (thumbnail != null) 'thumbnail': thumbnail,
        if (duration != null) 'duration': duration,
        if (extractor != null) 'extractor': extractor,
        'formats': formats.map((f) => f.toJson()).toList(),
        'entries': entries.map((e) => e.toJson()).toList(),
      };
}

Map<String, dynamic> _decodeLine(String line) {
  final decoded = jsonDecode(line);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('yt-dlp output line is not a JSON object');
  }
  return decoded;
}

/// يحوّل قيمة JSON إلى int، أو null إن تعذّر.
///
/// دفاع ضد JSON غير موثوق: القيم اللانهائية/NaN ترمي في `toInt()`
/// (مُثبت باختبار استكشافي)، والقيم السالبة غير صالحة لأي حقل رقمي
/// هنا (ارتفاع/عرض/حجم/معدل بت) فتُعامل كمفقودة. القيم المحدودة
/// الضخمة تُقصّ إلى int64 الأقصى بواسطة `toInt()` نفسه.
int? _asInt(Object? value) {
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

/// يحوّل قيمة JSON إلى double، أو null إن تعذّر.
///
/// دفاع ضد JSON غير موثوق: اللانهائية/NaN والسالبة (مدة سالبة بلا
/// معنى) تُعامل كمفقودة، حتى لا ترمي `formatDuration` لاحقًا عند
/// `round()` (مُثبت باختبار استكشافي).
double? _asDouble(Object? value) {
  if (value == null) return null;
  if (value is double) {
    if (!value.isFinite || value < 0) return null;
    return value;
  }
  if (value is int) {
    if (value < 0) return null;
    return value.toDouble();
  }
  final parsed = double.tryParse(value.toString());
  return parsed == null || !parsed.isFinite || parsed < 0 ? null : parsed;
}
