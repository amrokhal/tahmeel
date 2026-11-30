import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/strings_ar.dart';
import '../models/download_item.dart';
import '../models/media_info.dart';
import '../services/download_manager.dart';
import '../services/ytdlp_service.dart';
import '../theme/app_theme.dart';
import '../utils/download_options.dart';
import '../utils/formatters.dart';
import '../utils/platform_detector.dart';
import '../utils/ytdlp_errors.dart';

enum _AnalysisState { loading, loaded, error, empty }

/// شاشة تحليل الرابط: تعرض الصورة المصغّرة والعنوان والمنصة والمدة
/// والجودات والصيغ المتاحة، وزر تحميل واضح.
///
/// - قبل أي استدعاء لـ `getInfo` تُكشف المنصة من الرابط؛ المنصات غير
///   المدعومة تُرفض برسالة عربية واضحة دون الوصول إلى yt-dlp.
/// - فيديو منفرد: قائمتا خيارات فيديو وصوت (اختيار واحد) مبنيتان من
///   صيغ yt-dlp الفعلية — الفيديو بلا صوت يُدمج مع أفضل صوت
///   (`137+140`)، وMP3 يُستخرج عبر FFmpeg.
/// - ألبوم (كاروسيل إنستغرام / سلايدشو تيك توك): قائمة مدخلات مع
///   تحديد فردي + "تحديد الكل" + "تحميل الكل".
/// - الخيار المحدد افتراضيًا يتبع الجودة الافتراضية من الإعدادات
///   (`defaultQuality`: 'best' / '1080' / '720' / '480' / '360' /
///   'audio') — تُمرَّر من الرئيسية بعد قراءتها من قاعدة البيانات.
class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({
    super.key,
    required this.url,
    required this.ytdlpService,
    required this.downloadManager,
    this.defaultQuality = 'best',
  });

  final String url;
  final YtdlpService ytdlpService;
  final DownloadManager downloadManager;

  /// الجودة الافتراضية المحفوظة في الإعدادات.
  final String defaultQuality;

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  _AnalysisState _state = _AnalysisState.loading;
  MediaInfo? _info;
  DetectedPlatform _detectedPlatform = const DetectedPlatform(
    PlatformId.unknown,
    '',
  );
  String? _errorMessage;
  DownloadOption? _selectedOption;
  final Set<String> _selectedEntryIds = {};

  @override
  void initState() {
    super.initState();
    _analyze();
  }

  Future<void> _analyze() async {
    setState(() {
      _state = _AnalysisState.loading;
      _errorMessage = null;
    });
    // كشف المنصة أولًا: غير المدعومة تُرفض دون استدعاء yt-dlp.
    final detected = detectPlatform(widget.url);
    if (!detected.isSupported) {
      if (!mounted) return;
      setState(() {
        _detectedPlatform = detected;
        _errorMessage = StringsAr.errorUnsupportedPlatform;
        _state = _AnalysisState.error;
      });
      return;
    }
    _detectedPlatform = detected;
    try {
      final info = await widget.ytdlpService.getInfo(widget.url);
      if (!mounted) return;
      if (info.isAlbum) {
        _selectedEntryIds
          ..clear()
          ..addAll(info.entries.map((e) => e.id));
      }
      if (info.formats.isEmpty && info.entries.isEmpty) {
        setState(() {
          _info = info;
          _state = _AnalysisState.empty;
        });
        return;
      }
      final videoOptions = buildVideoOptions(info);
      final audioOptions = buildAudioOptions(info);
      setState(() {
        _info = info;
        // الخيار الافتراضي يتبع الجودة الافتراضية من الإعدادات
        // (المرحلة 7) — كان سابقًا أول خيار فيديو دائمًا مهما كانت
        // الجودة المحفوظة.
        _selectedOption = selectDefaultOption(
          videoOptions: videoOptions,
          audioOptions: audioOptions,
          defaultQuality: widget.defaultQuality,
        );
        _state = _AnalysisState.loaded;
      });
    } on YtdlpException catch (e) {
      if (!mounted) return;
      setState(() {
        // رسالة yt-dlp الخام (إنجليزية غالبًا) تُترجم إلى عربية مفهومة.
        _errorMessage = mapYtdlpError(e.message);
        _state = _AnalysisState.error;
      });
    }
  }

  /// يبدأ تحميلًا بخيار واحد عبر المدير (دون انتظار اكتماله).
  void _startDownloadWithOption({
    required DownloadOption option,
    required String url,
    required String title,
    required String platform,
    String? thumbnail,
    double? durationSeconds,
  }) {
    unawaited(
      widget.downloadManager.startDownload(
        url: option.url ?? url,
        title: title,
        platform: platform,
        mediaType: option.mediaType,
        formatId: option.formatId,
        audioFormat: option.audioFormat,
        qualityLabel: option.label,
        thumbnail: thumbnail,
        totalBytes: option.totalBytes,
        durationSeconds: durationSeconds,
      ),
    );
  }

  void _showStarted() {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text(StringsAr.downloadStarted)));
  }

  Future<void> _downloadSelected() async {
    final info = _info;
    final option = _selectedOption;
    if (info == null || option == null) return;
    _startDownloadWithOption(
      option: option,
      url: info.sourceUrl,
      title: info.title ?? StringsAr.unknownTitle,
      platform: _platformName(info),
      thumbnail: info.thumbnail,
      durationSeconds: info.duration,
    );
    _showStarted();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  /// يبني خيار تحميل مدخل ألبوم واحد (صورة برابطها المباشر، أو فيديو
  /// بأفضل جودة مدمجة مع الصوت).
  DownloadOption? _optionForEntry(AlbumEntry entry) {
    if (entry.isImage) {
      if (entry.url == null) return null;
      final label = entry.width != null && entry.height != null
          ? '${entry.width}x${entry.height}'
          : StringsAr.imageLabel;
      return DownloadOption(
        label: label,
        formatId: 'image',
        mediaType: MediaType.image,
        url: entry.url,
        ext: entry.ext,
      );
    }
    return bestVideoOptionForEntry(entry);
  }

  Future<void> _downloadEntry(AlbumEntry entry) async {
    final info = _info;
    if (info == null) return;
    final option = _optionForEntry(entry);
    if (option == null) return;
    _startDownloadWithOption(
      option: option,
      url: entry.webpageUrl ?? info.sourceUrl,
      title: entry.title ?? info.title ?? StringsAr.unknownTitle,
      platform: _platformName(info),
      thumbnail: entry.displayImage,
      durationSeconds: entry.duration ?? info.duration,
    );
    _showStarted();
  }

  void _downloadEntrySilent(AlbumEntry entry) {
    final info = _info;
    if (info == null) return;
    final option = _optionForEntry(entry);
    if (option == null) return;
    _startDownloadWithOption(
      option: option,
      url: entry.webpageUrl ?? info.sourceUrl,
      title: entry.title ?? info.title ?? StringsAr.unknownTitle,
      platform: _platformName(info),
      thumbnail: entry.displayImage,
      durationSeconds: entry.duration ?? info.duration,
    );
  }

  Future<void> _downloadAllSelected() async {
    final info = _info;
    if (info == null) return;
    for (final entry in info.entries) {
      if (_selectedEntryIds.contains(entry.id)) {
        _downloadEntrySilent(entry);
      }
    }
    _showStarted();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  /// اسم المنصة للعرض: المكتشفة من الرابط أولًا، ثم اسم المستخرج.
  String _platformName(MediaInfo info) {
    if (_detectedPlatform.isSupported) return _detectedPlatform.displayName;
    return info.platformDisplayName;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(StringsAr.analysisTitle)),
      body: switch (_state) {
        _AnalysisState.loading => const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text(StringsAr.analyzing),
            ],
          ),
        ),
        _AnalysisState.error => _buildError(),
        _AnalysisState.empty => _buildError(
          message: StringsAr.errorNoMediaFound,
        ),
        _AnalysisState.loaded => _buildLoaded(),
      },
    );
  }

  Widget _buildError({String? message}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 56,
              color: AppColors.error,
            ),
            const SizedBox(height: 16),
            Text(
              message ?? _errorMessage ?? StringsAr.errorUnknown,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _analyze,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text(StringsAr.retry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoaded() {
    final info = _info!;
    final videoOptions = buildVideoOptions(info);
    final audioOptions = buildAudioOptions(info);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildMediaHeader(info),
        const SizedBox(height: 20),
        if (info.isAlbum) ...[
          _buildAlbumSection(info),
        ] else ...[
          _buildOptionSection(
            title: StringsAr.videoSection,
            options: videoOptions,
            emptyText: StringsAr.noVideoFormats,
          ),
          const SizedBox(height: 16),
          _buildOptionSection(
            title: StringsAr.audioSection,
            options: audioOptions,
            emptyText: StringsAr.noAudioFormats,
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _selectedOption == null ? null : _downloadSelected,
              icon: const Icon(Icons.download_rounded),
              label: const Text(StringsAr.downloadButton),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMediaHeader(MediaInfo info) {
    final platformName = _platformName(info);
    return Card(
      elevation: 0,
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.babyBlue),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: _buildThumbnail(info.thumbnail),
            ),
            const SizedBox(height: 12),
            Text(
              info.title ?? StringsAr.unknownTitle,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (platformName.isNotEmpty)
                  Chip(
                    label: Text(platformName),
                    backgroundColor: AppColors.babyBlue,
                  ),
                if (info.duration != null)
                  Chip(
                    label: Text(
                      '${StringsAr.durationLabel}: ${Formatters.formatDuration(info.duration)}',
                    ),
                    backgroundColor: AppColors.babyBlue,
                  ),
                if (info.isAlbum)
                  Chip(
                    label: Text(
                      '${StringsAr.albumTitle} • ${info.entries.length} ${StringsAr.albumItems}',
                    ),
                    backgroundColor: AppColors.babyBlue,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// صورة مصغّرة حقيقية من الشبكة مع مؤشر تحميل وبديل عند الفشل
  /// (لا مربع أزرق ساكن كما في المرحلة 3).
  Widget _buildThumbnail(String? url) {
    const height = 190.0;
    const placeholder = _ThumbnailPlaceholder(height: height);
    if (url == null || url.isEmpty) return placeholder;
    return Image.network(
      url,
      height: height,
      width: double.infinity,
      fit: BoxFit.cover,
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        return const _ThumbnailPlaceholder(height: height, loading: true);
      },
      errorBuilder: (_, _, _) => placeholder,
    );
  }

  Widget _buildOptionSection({
    required String title,
    required List<DownloadOption> options,
    required String emptyText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: AppColors.deepSky,
          ),
        ),
        const SizedBox(height: 8),
        if (options.isEmpty)
          Text(emptyText, style: const TextStyle(color: AppColors.textSecondary))
        else
          ...options.map((option) {
            final selected = _selectedOption == option;
            final size = Formatters.formatBytes(option.totalBytes);
            final subtitle = [
              if (option.ext != null && option.ext!.isNotEmpty) option.ext!,
              if (size.isNotEmpty) '${StringsAr.fileSizeLabel}: $size',
            ].join(' • ');
            return Card(
              elevation: 0,
              color: selected ? AppColors.babyBlue : AppColors.card,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: selected
                      ? AppColors.babyBlueDark
                      : AppColors.babyBlue,
                ),
              ),
              child: RadioListTile<DownloadOption>(
                value: option,
                groupValue: _selectedOption,
                onChanged: (value) => setState(() => _selectedOption = value),
                title: Text(
                  option.label,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: subtitle.isEmpty ? null : Text(subtitle),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildAlbumSection(MediaInfo info) {
    final allSelected =
        _selectedEntryIds.length == info.entries.length &&
        info.entries.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${StringsAr.albumTitle} • ${info.entries.length} ${StringsAr.albumItems}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.deepSky,
                ),
              ),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  if (allSelected) {
                    _selectedEntryIds.clear();
                  } else {
                    _selectedEntryIds.addAll(
                      info.entries.map((e) => e.id),
                    );
                  }
                });
              },
              child: Text(
                allSelected ? StringsAr.deselectAll : StringsAr.selectAll,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          StringsAr.albumDownloadHint,
          style: TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 8),
        ...info.entries.map((entry) {
          final selected = _selectedEntryIds.contains(entry.id);
          return Card(
            elevation: 0,
            color: AppColors.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: AppColors.babyBlue),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 4,
              ),
              child: Row(
                children: [
                  Checkbox(
                    value: selected,
                    onChanged: (value) {
                      setState(() {
                        if (value == true) {
                          _selectedEntryIds.add(entry.id);
                        } else {
                          _selectedEntryIds.remove(entry.id);
                        }
                      });
                    },
                  ),
                  _buildEntryThumb(entry),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.title ??
                              '${StringsAr.imageLabel} ${info.entries.indexOf(entry) + 1}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          entry.width != null && entry.height != null
                              ? '${entry.width}x${entry.height}'
                              : (entry.ext ?? ''),
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: StringsAr.downloadButton,
                    icon: const Icon(
                      Icons.download_rounded,
                      color: AppColors.deepSky,
                    ),
                    onPressed: () => _downloadEntry(entry),
                  ),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _selectedEntryIds.isEmpty ? null : _downloadAllSelected,
            icon: const Icon(Icons.download_rounded),
            label: Text(
              '${StringsAr.downloadAll} (${StringsAr.selectedItems(_selectedEntryIds.length)})',
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEntryThumb(AlbumEntry entry) {
    final image = entry.displayImage;
    const placeholder = _ThumbnailPlaceholder(
      width: 56,
      height: 56,
      small: true,
    );
    if (image == null) return placeholder;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        image,
        width: 56,
        height: 56,
        fit: BoxFit.cover,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return placeholder;
        },
        errorBuilder: (_, _, _) => placeholder,
      ),
    );
  }
}

/// بديل الصورة المصغّرة: صندوق أزرق فاتح بأيقونة صورة، مع مؤشر
/// تحميل دائري صغير أثناء جلب الصورة من الشبكة.
class _ThumbnailPlaceholder extends StatelessWidget {
  const _ThumbnailPlaceholder({
    this.width,
    required this.height,
    this.small = false,
    this.loading = false,
  });

  final double? width;
  final double height;
  final bool small;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width ?? double.infinity,
      height: height,
      color: AppColors.babyBlue,
      child: Center(
        child: loading
            ? const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            : Icon(
                Icons.image_rounded,
                size: small ? 24 : 48,
                color: AppColors.deepSky,
              ),
      ),
    );
  }
}
