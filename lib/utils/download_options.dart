import '../l10n/strings_ar.dart';
import '../models/download_item.dart';
import '../models/media_info.dart';

/// خيار تحميل واحد يُعرض للمستخدم — يبنيه Dart من صيغ yt-dlp.
///
/// يحلّ محل تمرير `formatId` الخام مباشرة إلى الجسر (المرحلة 3):
/// - صيغة فيديو بلا صوت تُدمج مع أفضل صوت (`137+140`) بدل تحميل
///   فيديو صامت — خطأ كان موجودًا في المرحلة 3.
/// - خيار "الأفضل/الأصلية" يطلب `bestvideo+bestaudio/best`.
/// - خيار MP3 يطلب استخراج الصوت عبر FFmpeg (`audioFormat = 'mp3'`).
/// - الصور تُحمَّل من رابطها المباشر (`formatId = 'image'`).
class DownloadOption {
  const DownloadOption({
    required this.label,
    required this.formatId,
    this.audioFormat,
    required this.mediaType,
    this.totalBytes,
    this.url,
    this.ext,
  });

  /// التسمية المعروضة، مثل "1080p" أو "MP3" أو "الأفضل".
  final String label;

  /// قيمة `-f` عند yt-dlp؛ `'image'` تعني تحميل الرابط المباشر كما هو.
  final String formatId;

  /// صيغة استخراج الصوت عبر FFmpeg (مثل `'mp3'`)، أو null بلا تحويل.
  final String? audioFormat;

  final MediaType mediaType;
  final int? totalBytes;

  /// رابط مباشر للصور (يُمرَّر كـ url للجسر بدل رابط الصفحة).
  final String? url;

  final String? ext;

  bool get isAudioExtraction => audioFormat != null;

  // مساواة بالقيمة (لا بالهوية): شاشة التحليل تعيد بناء قوائم
  // الخيارات عند كل `build`، فيجب أن يبقى الخيار المحدد مطابقًا
  // بعد إعادة البناء.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DownloadOption &&
          label == other.label &&
          formatId == other.formatId &&
          audioFormat == other.audioFormat &&
          mediaType == other.mediaType &&
          url == other.url;

  @override
  int get hashCode =>
      Object.hash(label, formatId, audioFormat, mediaType, url);
}

/// جمع مشبَع (saturating): مجموع حجمَي فيديو+صوت من JSON غير موثوق
/// قد يلتفّ حول int64 الأقصى فيصير سالبًا (مُثبت باختبار استكشافي:
/// maxInt64 + 1 = minInt64). عند تجاوز الحد يُعاد int64 الأقصى.
int saturatingAdd(int a, int b) {
  const maxInt = 9223372036854775807;
  if (b > 0 && a > maxInt - b) return maxInt;
  if (b < 0 && a < -9223372036854775808 - b) return -9223372036854775808;
  return a + b;
}

/// أفضل صوت للدمج في حاوية mp4: يفضّل AAC (m4a) على غيره لتوافق
/// الدمج، وإلا أفضل صوت متاح.
MediaFormat? bestMergingAudio(List<MediaFormat> audios) {
  if (audios.isEmpty) return null;
  for (final audio in audios) {
    if (audio.ext == 'm4a' || audio.ext == 'aac' || audio.ext == 'mp4') {
      return audio;
    }
  }
  return audios.first;
}

/// صيغ الفيديو بلا تكرار ارتفاع، مرتبة تنازليًا.
List<MediaFormat> dedupVideoFormats(List<MediaFormat> formats) {
  final videos = formats
      .where((f) => !f.isAudioOnly && f.height != null)
      .toList()
    ..sort((a, b) => (b.height ?? 0).compareTo(a.height ?? 0));
  final seenHeights = <int>{};
  final deduped = <MediaFormat>[];
  for (final format in videos) {
    if (seenHeights.add(format.height!)) deduped.add(format);
  }
  return deduped;
}

/// خيارات الفيديو: "الأفضل" أولًا، ثم الجودات المتاحة فعليًا
/// (2160/1080/720/480/360...). تُعرض فقط الصيغ الموجودة في JSON.
List<DownloadOption> buildVideoOptions(MediaInfo info) {
  final options = <DownloadOption>[];
  if (info.formats.isEmpty) return options;
  final audios = info.audioFormats;
  final mergeAudio = bestMergingAudio(audios);
  options.add(
    DownloadOption(
      label: StringsAr.originalQuality,
      formatId: 'bestvideo+bestaudio/best',
      mediaType: MediaType.video,
    ),
  );
  for (final format in info.videoFormats) {
    String formatId;
    int? totalBytes = format.bestFilesize;
    if (format.hasVideoAndAudio) {
      formatId = format.formatId;
    } else if (mergeAudio != null) {
      formatId = '${format.formatId}+${mergeAudio.formatId}';
      final audioSize = mergeAudio.bestFilesize;
      if (totalBytes != null && audioSize != null) {
        totalBytes = saturatingAdd(totalBytes, audioSize);
      }
    } else {
      formatId = format.formatId;
    }
    options.add(
      DownloadOption(
        label: '${format.height}p',
        formatId: formatId,
        mediaType: MediaType.video,
        totalBytes: totalBytes,
        ext: format.ext,
      ),
    );
  }
  return options;
}

/// خيارات الصوت: MP3 (استخراج عبر FFmpeg) ثم M4A ثم الصوت الأصلي.
/// تُعرض فقط الصيغ الموجودة فعليًا؛ يُحذف المكرر بنفس معرّف الصيغة.
List<DownloadOption> buildAudioOptions(MediaInfo info) {
  final options = <DownloadOption>[];
  final audios = info.audioFormats;
  if (audios.isEmpty) return options;
  final best = audios.first;
  final mergeAudio = bestMergingAudio(audios);
  final seenKeys = <String>{};

  void addIfNew(DownloadOption option) {
    // مفتاح التمييز يشمل صيغة الاستخراج: MP3 وM4A قد يشتركان في
    // معرّف الصيغة نفسه (140) مع اختلاف التحويل.
    if (seenKeys.add('${option.formatId}|${option.audioFormat ?? ''}')) {
      options.add(option);
    }
  }

  // MP3: استخراج من أفضل صوت (يفضّل AAC كمصدر).
  final mp3Source = mergeAudio ?? best;
  addIfNew(
    DownloadOption(
      label: StringsAr.mp3OptionLabel,
      formatId: mp3Source.formatId,
      audioFormat: 'mp3',
      mediaType: MediaType.audio,
      totalBytes: mp3Source.bestFilesize,
      ext: 'mp3',
    ),
  );
  // M4A: أفضل صوت بصيغة m4a.
  final m4a = audios.where((a) => a.ext == 'm4a').toList();
  if (m4a.isNotEmpty) {
    addIfNew(
      DownloadOption(
        label: StringsAr.m4aOptionLabel,
        formatId: m4a.first.formatId,
        mediaType: MediaType.audio,
        totalBytes: m4a.first.bestFilesize,
        ext: 'm4a',
      ),
    );
  }
  // الأصلي: أفضل صوت كما هو.
  addIfNew(
    DownloadOption(
      label: best.ext.isEmpty
          ? StringsAr.originalAudioLabel
          : StringsAr.originalAudioWithExt(best.ext),
      formatId: best.formatId,
      mediaType: MediaType.audio,
      totalBytes: best.bestFilesize,
      ext: best.ext,
    ),
  );
  return options;
}

/// خيارات الصور:
/// - ألبوم: كل مدخل صورة خيار مستقل برابطه المباشر.
/// - وسائط منفردة: الصورة المصغّرة (أعلى دقة يبلغ عنها yt-dlp) كخيار واحد.
List<DownloadOption> buildImageOptions(MediaInfo info) {
  final options = <DownloadOption>[];
  if (info.isAlbum) {
    var index = 0;
    for (final entry in info.entries) {
      index++;
      if (!entry.isImage || entry.url == null) continue;
      final label = entry.width != null && entry.height != null
          ? '${StringsAr.imageLabel} $index • ${entry.width}x${entry.height}'
          : '${StringsAr.imageLabel} $index';
      options.add(
        DownloadOption(
          label: label,
          formatId: 'image',
          mediaType: MediaType.image,
          url: entry.url,
          ext: entry.ext,
        ),
      );
    }
    return options;
  }
  if (info.thumbnail != null && info.thumbnail!.isNotEmpty) {
    options.add(
      DownloadOption(
        label: StringsAr.bestImageLabel,
        formatId: 'image',
        mediaType: MediaType.image,
        url: info.thumbnail,
        ext: 'jpg',
      ),
    );
  }
  return options;
}

/// أفضل خيار فيديو لمدخل ألبوم غير صورة (يُدمج مع أفضل صوت للمدخل).
DownloadOption? bestVideoOptionForEntry(AlbumEntry entry) {
  final videos = dedupVideoFormats(entry.formats);
  if (videos.isEmpty) return null;
  final audios = entry.formats.where((f) => f.isAudioOnly).toList()
    ..sort((a, b) => (b.abr ?? 0).compareTo(a.abr ?? 0));
  final format = videos.first;
  final mergeAudio = bestMergingAudio(audios);
  final formatId = format.hasVideoAndAudio || mergeAudio == null
      ? format.formatId
      : '${format.formatId}+${mergeAudio.formatId}';
  return DownloadOption(
    label: '${format.height}p',
    formatId: formatId,
    mediaType: MediaType.video,
    totalBytes: format.bestFilesize,
    ext: format.ext,
  );
}

/// يختار الخيار الافتراضي من قوائم الخيارات المبنية، حسب الجودة
/// الافتراضية المحفوظة في الإعدادات (المرحلة 7).
///
/// القيم: `'best'` ← أول خيار فيديو ("الجودة الأصلية")؛ `'1080'` /
/// `'720'` / `'480'` / `'360'` ← خيار الفيديو بذلك الارتفاع؛
/// `'audio'` ← أول خيار صوت. عند غياب المطلوب (مثلًا لا يوجد 1080p
/// لهذا الرابط) يُرجع أول خيار فيديو، ثم أول خيار صوت، ثم null.
DownloadOption? selectDefaultOption({
  required List<DownloadOption> videoOptions,
  required List<DownloadOption> audioOptions,
  required String defaultQuality,
}) {
  if (defaultQuality == 'audio') {
    if (audioOptions.isNotEmpty) return audioOptions.first;
  } else if (defaultQuality != 'best') {
    final wanted = '${defaultQuality}p';
    for (final option in videoOptions) {
      if (option.label == wanted) return option;
    }
  }
  if (videoOptions.isNotEmpty) return videoOptions.first;
  if (audioOptions.isNotEmpty) return audioOptions.first;
  return null;
}
