import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../db/app_database.dart';
import '../l10n/strings_ar.dart';
import '../models/download_item.dart';
import '../services/clipboard_service.dart';
import '../services/download_manager.dart';
import '../services/ytdlp_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/platform_detector.dart';
import 'analysis_screen.dart';

/// الشاشة الرئيسية: الشعار، حقل الرابط، لصق/تحليل، كشف الحافظة،
/// التحميلات النشطة، أحدث التحميلات.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.downloadManager,
    required this.database,
    required this.ytdlpService,
    required this.onGoToDownloads,
  });

  final DownloadManager downloadManager;
  final AppDatabase database;
  final YtdlpService ytdlpService;
  final VoidCallback onGoToDownloads;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _linkController = TextEditingController();
  String? _detectedLink;
  List<DownloadItem> _recent = [];

  /// معرّفات أحدث 5 مكتملات كما عُرضت آخر مرة — تُستخدم لتفادي
  /// استعلام قاعدة البيانات عند كل إشعار من المدير: أحداث التقدّم
  /// تصل عدة مرات في الثانية، وقائمة "أحدث التحميلات" لا تتغير إلا
  /// عند اكتمال تحميل جديد (أو حذف مكتمل)، فلا داعي لإعادة القراءة.
  Set<String> _lastRecentIds = {};

  Set<String> _currentRecentIds() => widget.downloadManager.completedItems
      .take(5)
      .map((item) => item.id)
      .toSet();

  @override
  void initState() {
    super.initState();
    widget.downloadManager.addListener(_reloadRecent);
    _loadRecent();
    _checkClipboard();
  }

  @override
  void dispose() {
    widget.downloadManager.removeListener(_reloadRecent);
    _linkController.dispose();
    super.dispose();
  }

  /// أحدث 5 تحميلات مكتملة — تُشتق من ذاكرة المدير مباشرةً، لا من
  /// استعلام قاعدة بيانات: المدير يحمّل كل السجل في `init()` (قبل
  /// `runApp` في main)، فالقائمة مكتملة في الذاكرة دائمًا. هذا يلغي
  /// أيضًا سباقًا قديمًا: `_applyUpdate` يُخطر المستمعين قبل وصول
  /// كتابة قاعدة البيانات، فاستعلام بعد إشعار اكتمال قد يقرأ بيانات
  /// قديمة ويفوّت العنصر المكتمل للتو.
  void _loadRecent() {
    final recent = widget.downloadManager.completedItems.take(5).toList();
    if (!mounted) return;
    setState(() {
      _recent = recent;
      _lastRecentIds = recent.map((item) => item.id).toSet();
    });
  }

  /// يُستدعى عند كل إشعار من المدير — لكنه يعيد بناء القائمة فقط
  /// إن تغيّرت مجموعة المكتملات فعلًا (اكتمال جديد)، وإلا يتجاهل
  /// الإشعار (أحداث تقدّم لا تؤثر في هذه القائمة).
  void _reloadRecent() {
    final current = _currentRecentIds();
    if (current.length == _lastRecentIds.length &&
        current.containsAll(_lastRecentIds)) {
      return;
    }
    _loadRecent();
  }

  Future<void> _checkClipboard() async {
    final link = await ClipboardService.readLinkFromClipboard();
    if (!mounted || link == null) return;
    if (_linkController.text.isNotEmpty) return;
    setState(() => _detectedLink = link);
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.isEmpty) return;
    setState(() {
      _linkController.text = text;
      _detectedLink = null;
    });
  }

  /// يقرأ الجودة الافتراضية من الإعدادات (أو 'best' عند غيابها/
  /// تعذّر قراءتها) ثم يفتح شاشة التحليل بها.
  Future<void> _analyze() async {
    final raw = _linkController.text.trim();
    final url = ClipboardService.extractUrl(raw);
    if (url == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(StringsAr.errorInvalidLink)),
      );
      return;
    }
    // المنصات غير المدعومة تُرفض هنا برسالة واضحة دون فتح شاشة التحليل.
    if (!detectPlatform(url).isSupported) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(StringsAr.errorUnsupportedPlatform)),
      );
      return;
    }
    String defaultQuality = 'best';
    try {
      defaultQuality =
          await widget.database.getSetting('default_quality') ?? 'best';
    } catch (_) {
      // القراءة ثانوية — الافتراضي 'best' يفي بالغرض.
    }
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AnalysisScreen(
          url: url,
          ytdlpService: widget.ytdlpService,
          downloadManager: widget.downloadManager,
          defaultQuality: defaultQuality,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(StringsAr.appName)),
      body: ListenableBuilder(
        listenable: widget.downloadManager,
        builder: (context, _) {
          final active = widget.downloadManager.activeItems;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _buildHeader(),
              const SizedBox(height: 24),
              _buildLinkCard(),
              if (_detectedLink != null) ...[
                const SizedBox(height: 12),
                _buildClipboardBanner(),
              ],
              const SizedBox(height: 24),
              _buildSectionTitle(
                StringsAr.activeDownloads,
                onSeeAll: active.isEmpty ? null : widget.onGoToDownloads,
              ),
              const SizedBox(height: 8),
              if (active.isEmpty)
                _buildEmptyBox(StringsAr.noActiveDownloads)
              else
                ...active.take(3).map(_buildActiveDownloadTile),
              const SizedBox(height: 24),
              _buildSectionTitle(StringsAr.recentDownloads),
              const SizedBox(height: 8),
              if (_recent.isEmpty)
                _buildEmptyBox(StringsAr.noDownloadsYet)
              else
                ..._recent.map(_buildRecentTile),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      children: [
        Container(
          width: 88,
          height: 88,
          decoration: const BoxDecoration(
            color: AppColors.babyBlue,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.download_rounded,
            size: 48,
            color: AppColors.deepSky,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          StringsAr.appName,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: AppColors.deepSky,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          StringsAr.appTagline,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildLinkCard() {
    return Card(
      elevation: 0,
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.babyBlue),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _linkController,
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.left,
              decoration: InputDecoration(
                hintText: StringsAr.pasteLinkHint,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.link_rounded),
              ),
              keyboardType: TextInputType.url,
              onSubmitted: (_) => _analyze(),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pasteFromClipboard,
                    icon: const Icon(Icons.content_paste_rounded),
                    label: const Text(StringsAr.pasteButton),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _analyze,
                    icon: const Icon(Icons.search_rounded),
                    label: const Text(StringsAr.analyzeButton),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClipboardBanner() {
    return Card(
      elevation: 0,
      color: AppColors.babyBlue,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.link_rounded, color: AppColors.deepSky),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                StringsAr.clipboardDetected,
                style: TextStyle(color: AppColors.deepSky),
              ),
            ),
            TextButton(
              onPressed: () {
                setState(() {
                  _linkController.text = _detectedLink ?? '';
                  _detectedLink = null;
                });
              },
              child: const Text(StringsAr.useClipboardLink),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, {VoidCallback? onSeeAll}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: AppColors.deepSky,
            ),
          ),
        ),
        if (onSeeAll != null)
          TextButton(
            onPressed: onSeeAll,
            child: const Text(StringsAr.downloadsTitle),
          ),
      ],
    );
  }

  Widget _buildEmptyBox(String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.babyBlue),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: AppColors.textSecondary),
      ),
    );
  }

  Widget _buildActiveDownloadTile(DownloadItem item) {
    return Card(
      elevation: 0,
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.babyBlue),
      ),
      child: ListTile(
        leading: _buildTypeIcon(item.mediaType),
        title: Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            LinearProgressIndicator(
              value: (item.progress / 100).clamp(0, 1),
              backgroundColor: AppColors.babyBlue,
              color: AppColors.babyBlueDark,
            ),
            const SizedBox(height: 4),
            Text(
              '${Formatters.formatPercent(item.progress)} • ${item.qualityLabel}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        onTap: widget.onGoToDownloads,
      ),
    );
  }

  Widget _buildRecentTile(DownloadItem item) {
    return Card(
      elevation: 0,
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.babyBlue),
      ),
      child: ListTile(
        leading: _buildTypeIcon(item.mediaType),
        title: Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${item.platform} • ${item.qualityLabel} • ${Formatters.formatBytes(item.fileSize)}',
          style: const TextStyle(
            fontSize: 12,
            color: AppColors.textSecondary,
          ),
        ),
        trailing: const Icon(
          Icons.check_circle_rounded,
          color: AppColors.success,
        ),
      ),
    );
  }

  Widget _buildTypeIcon(MediaType type) {
    final icon = switch (type) {
      MediaType.video => Icons.play_circle_filled_rounded,
      MediaType.audio => Icons.audiotrack_rounded,
      MediaType.image => Icons.image_rounded,
    };
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: AppColors.babyBlue,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: AppColors.deepSky),
    );
  }
}
