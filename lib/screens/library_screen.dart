import 'dart:async';
import 'dart:io';

import 'package:open_file_plus/open_file_plus.dart';
import 'package:share_plus/share_plus.dart';

import 'package:material_ui/material_ui.dart';

import '../db/app_database.dart';
import '../l10n/strings_ar.dart';
import '../models/download_item.dart';
import '../services/audio_player_service.dart';
import '../services/download_manager.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import 'audio_player_screen.dart';
import 'image_viewer_screen.dart';
import 'video_player_screen.dart';

/// خيارات ترتيب المكتبة.
enum LibrarySort { newest, oldest, largest, name }

/// شاشة المكتبة: تبويبات فيديو/صوت/صور مع عدّادات، بحث، ترتيب،
/// بطاقات ملفات (صورة مصغّرة حقيقية للصور، وشارة مدة للفيديو والصوت)،
/// ومشاركة/حذف/فتح بتطبيق آخر.
///
/// - النقر على فيديو يفتح مشغّل الفيديو المدمج، وعلى صوت يشغّله في
///   المشغّل الصوتي (مع مشغّل مصغّر أسفل الشاشة)، وعلى صورة يفتح
///   عارض الصور (تكبير + تمرير).
/// - عند الفتح تُنظَّف السجلات القديمة التي اختفى ملفها من القرص
///   بهدوء (بلا رسائل مخيفة).
/// - السحب للأسفل يحدّث القائمة.
/// - عند توفر `downloadManager` (الحالة الطبيعية من MainShell)
///   تكون القائمة مصدرها ذاكرة المدير مباشرةً لا قاعدة البيانات:
///   المدير يحمّل كل السجل في `init()` ويعكس كل تغيير فورًا، فتظهر
///   التحميلات المكتملة حديثًا في المكتبة دون سحب للتحديث.
///   وبدونه (اختبارات) تُقرأ القائمة من قاعدة البيانات كما قبل.
///   وكل حذف (من المكتبة أو العارض أو المشغّل) يمرّ عبر المدير عند
///   توفره، حتى لا يعيد تحميلٌ لاحق إظهار سجلٍ حُذف من القاعدة
///   وبقي في ذاكرة المدير.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.database,
    this.downloadManager,
    this.audioControllerFactory,
  });

  final AppDatabase database;

  /// مدير التحميلات — مصدر القائمة عند توفره (انظر أعلاه).
  final DownloadManager? downloadManager;

  /// مصنع متحكم التشغيل للمشغّل الصوتي — للحقن في الاختبارات فقط.
  final VideoPlayerControllerFactory? audioControllerFactory;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late final AudioPlayerService _audioService;
  final TextEditingController _searchController = TextEditingController();
  List<DownloadItem> _items = [];
  String _query = '';
  LibrarySort _sort = LibrarySort.newest;

  /// معرّفات المكتملات كما عُرضت آخر مرة — لتفادي إعادة التحميل عند
  /// كل إشعار من المدير (أحداث التقدّم لا تغيّر هذه القائمة).
  Set<String> _lastCompletedIds = {};

  Set<String> _completedIds() =>
      widget.downloadManager?.completedItems
          .map((item) => item.id)
          .toSet() ??
      {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _audioService = AudioPlayerService(
      controllerFactory: widget.audioControllerFactory,
    );
    _searchController.addListener(() {
      setState(() => _query = _searchController.text.trim());
    });
    if (widget.downloadManager != null) {
      _lastCompletedIds = _completedIds();
      widget.downloadManager!.addListener(_onManagerChanged);
    }
    _loadItems();
  }

  @override
  void dispose() {
    widget.downloadManager?.removeListener(_onManagerChanged);
    _tabController.dispose();
    _searchController.dispose();
    _audioService.dispose();
    super.dispose();
  }

  /// يعيد تحميل القائمة فقط إن تغيّرت مجموعة المكتملات (اكتمال
  /// جديد أو حذف) — لا عند أحداث التقدّم.
  void _onManagerChanged() {
    final current = _completedIds();
    if (current.length == _lastCompletedIds.length &&
        current.containsAll(_lastCompletedIds)) {
      return;
    }
    _loadItems();
  }

  Future<void> _loadItems() async {
    // مع المدير: القائمة من ذاكرته مباشرةً (دائمًا حديثة، بلا سباق
    // مع كتابة قاعدة البيانات التي تصل بعد الإشعار). بدونه: من
    // قاعدة البيانات كما قبل.
    if (widget.downloadManager != null) {
      if (!mounted) return;
      final items = List.of(widget.downloadManager!.completedItems);
      setState(() {
        _items = items;
        _lastCompletedIds = items.map((i) => i.id).toSet();
      });
      unawaited(_cleanupStaleRecords());
      return;
    }
    final items = await widget.database.getAllDownloads(
      status: DownloadStatus.completed,
    );
    if (!mounted) return;
    // نسخة قابلة للتعديل: بعض تنفيذات AppDatabase تعيد قائمة
    // ثابتة الطول، و`_cleanupStaleRecords` يستدعي `removeWhere`
    // عليها (المرحلة 9: انهار مع القاعدة الوهمية).
    setState(() {
      _items = List.of(items);
      _lastCompletedIds = items.map((i) => i.id).toSet();
    });
    // تنظيف السجلات القديمة في الخلفية دون حجب الواجهة.
    unawaited(_cleanupStaleRecords());
  }

  /// يحذف بهدوء سجلات الملفات التي لم تعد موجودة على القرص.
  ///
  /// فحوص الوجود متوازية (`Future.wait`) لا متسلسلة: مع مئات السجلات
  /// كان الفحص المتسلسل يطول بلا داعٍ (المرحلة 9).
  Future<void> _cleanupStaleRecords() async {
    final checks = await Future.wait(
      List.of(_items).map((item) async {
        bool exists = false;
        try {
          exists = await File(item.resolvedFilePath).exists();
        } catch (_) {
          exists = false;
        }
        return (item: item, exists: exists);
      }),
    );
    final stale = checks
        .where((check) => !check.exists)
        .map((check) => check.item)
        .toList();
    if (stale.isEmpty || !mounted) return;
    for (final item in stale) {
      try {
        // مع المدير: الحذف عبره (ذاكرة + قاعدة) حتى لا يعيد تحميلٌ
        // لاحق إظهار السجل. بدونه: حذف قاعدة البيانات مباشرةً.
        final manager = widget.downloadManager;
        if (manager != null) {
          await manager.removeDownload(item.id);
        } else {
          await widget.database.deleteDownload(item.id);
        }
      } catch (_) {
        // تجاهل.
      }
    }
    if (!mounted) return;
    setState(
      () => _items.removeWhere((i) => stale.any((s) => s.id == i.id)),
    );
  }

  MediaType get _currentType => switch (_tabController.index) {
    1 => MediaType.audio,
    2 => MediaType.image,
    _ => MediaType.video,
  };

  int _countFor(MediaType type) =>
      _items.where((i) => i.mediaType == type).length;

  List<DownloadItem> get _visibleItems {
    final byType = _items.where((i) => i.mediaType == _currentType).toList();
    final filtered = _query.isEmpty
        ? byType
        : byType
              .where(
                (i) =>
                    i.title.toLowerCase().contains(_query.toLowerCase()) ||
                    i.platform.toLowerCase().contains(_query.toLowerCase()),
              )
              .toList();
    switch (_sort) {
      case LibrarySort.newest:
        filtered.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case LibrarySort.oldest:
        filtered.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      case LibrarySort.largest:
        filtered.sort(
          (a, b) => (b.fileSize ?? -1).compareTo(a.fileSize ?? -1),
        );
      case LibrarySort.name:
        filtered.sort((a, b) => a.title.compareTo(b.title));
    }
    return filtered;
  }

  String _sortLabel(LibrarySort sort) => switch (sort) {
    LibrarySort.newest => StringsAr.sortNewest,
    LibrarySort.oldest => StringsAr.sortOldest,
    LibrarySort.largest => StringsAr.sortLargest,
    LibrarySort.name => StringsAr.sortByName,
  };

  Future<void> _deleteItem(DownloadItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(StringsAr.deleteConfirmTitle),
        content: Text('${StringsAr.deleteConfirm}\n"${item.title}"'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(StringsAr.cancelAction),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(StringsAr.confirmDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // أوقف تشغيله إن كان الجاري في المشغّل الصوتي.
    unawaited(_audioService.stopIfCurrent(item.id));
    // الواجهة تُحدَّث فورًا، ثم يُنتظر حذف الملف والسجل قبل
    // إظهار التأكيد — حتى لا يعيد أي تحديثٍ لاحقٍ (سحب للتحديث
    // مثلًا) إظهار سجلٍ ما زال في القاعدة.
    setState(() => _items.removeWhere((i) => i.id == item.id));
    await _deleteFileAndRecord(item);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text(StringsAr.fileDeleted)));
  }

  /// يحذف الملف من التخزين إن وجد، ثم سجله من قاعدة البيانات.
  /// أخطاء الحذف تُبتلع — السجل في الواجهة أُزيل بالفعل.
  /// يُستخدم المسار النهائي الدقيق (من الجسر) عند توفره.
  /// مع المدير: السجل يُحذف عبره (ذاكرة + قاعدة) حتى لا يعيد
  /// تحميلٌ لاحق إظهاره.
  Future<void> _deleteFileAndRecord(DownloadItem item) async {
    final file = File(item.resolvedFilePath);
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // تجاهل — الملف ربما نُقل أو حُذف من قبل.
    }
    try {
      final manager = widget.downloadManager;
      if (manager != null) {
        await manager.removeDownload(item.id);
      } else {
        await widget.database.deleteDownload(item.id);
      }
    } catch (_) {
      // تجاهل — انظر أعلاه.
    }
  }

  Future<void> _shareItem(DownloadItem item) async {
    final file = File(item.resolvedFilePath);
    if (await file.exists()) {
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], text: item.title),
      );
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(StringsAr.errorUnknown)),
      );
    }
  }

  Future<void> _openItem(DownloadItem item) async {
    final file = File(item.resolvedFilePath);
    if (await file.exists()) {
      await OpenFile.open(file.path);
    }
  }

  Future<void> _openPlayer(DownloadItem item) async {
    switch (item.mediaType) {
      case MediaType.video:
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => VideoPlayerScreen(
              item: item,
              database: widget.database,
              downloadManager: widget.downloadManager,
              onDeleted: _loadItems,
            ),
          ),
        );
      case MediaType.audio:
        // قائمة الانتظار = الصوتيات كما تظهر للمستخدم (بحث + ترتيب).
        final queue = _visibleItems;
        final index = queue.indexWhere((i) => i.id == item.id);
        await _audioService.playQueue(
          queue,
          index < 0 ? 0 : index,
        );
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AudioPlayerScreen(service: _audioService),
          ),
        );
      case MediaType.image:
        final images = _visibleItems
            .where((i) => i.mediaType == MediaType.image)
            .toList();
        final index = images.indexWhere((i) => i.id == item.id);
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ImageViewerScreen(
              images: images,
              initialIndex: index < 0 ? 0 : index,
              database: widget.database,
              downloadManager: widget.downloadManager,
              onDeleted: _loadItems,
            ),
          ),
        );
    }
    if (mounted) await _loadItems();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(StringsAr.libraryTitle),
        actions: [
          PopupMenuButton<LibrarySort>(
            tooltip: StringsAr.sortLabel,
            icon: const Icon(Icons.sort_rounded),
            onSelected: (sort) => setState(() => _sort = sort),
            itemBuilder: (context) => LibrarySort.values
                .map(
                  (sort) => PopupMenuItem<LibrarySort>(
                    value: sort,
                    child: Row(
                      children: [
                        if (_sort == sort)
                          const Icon(Icons.check_rounded, size: 18)
                        else
                          const SizedBox(width: 18),
                        const SizedBox(width: 8),
                        Text(_sortLabel(sort)),
                      ],
                    ),
                  ),
                )
                .toList(),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.deepSky,
          unselectedLabelColor: AppColors.textSecondary,
          indicatorColor: AppColors.babyBlueDark,
          tabs: [
            Tab(
              text: '${StringsAr.videosTab} (${_countFor(MediaType.video)})',
              icon: const Icon(Icons.video_library_rounded),
            ),
            Tab(
              text: '${StringsAr.audioTab} (${_countFor(MediaType.audio)})',
              icon: const Icon(Icons.audiotrack_rounded),
            ),
            Tab(
              text: '${StringsAr.imagesTab} (${_countFor(MediaType.image)})',
              icon: const Icon(Icons.image_rounded),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: StringsAr.searchHint,
                prefixIcon: const Icon(Icons.search_rounded),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildList(),
                _buildList(),
                _buildList(),
              ],
            ),
          ),
          _buildMiniPlayer(),
        ],
      ),
    );
  }

  /// المشغّل الصوتي المصغّر — يظهر أسفل المكتبة أثناء تشغيل صوت.
  Widget _buildMiniPlayer() {
    return ListenableBuilder(
      listenable: _audioService,
      builder: (context, _) {
        final current = _audioService.current;
        if (current == null) return const SizedBox.shrink();
        return Material(
          color: AppColors.card,
          child: Container(
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: AppColors.babyBlue)),
            ),
            child: ListTile(
            leading: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.babyBlue,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.audiotrack_rounded,
                color: AppColors.deepSky,
              ),
            ),
            title: Text(
              current.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${Formatters.formatDuration(_audioService.position.inSeconds.toDouble())} / ${Formatters.formatDuration(_audioService.duration.inSeconds.toDouble())}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: _audioService.isPlaying
                      ? StringsAr.pause
                      : StringsAr.play,
                  icon: Icon(
                    _audioService.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                  ),
                  onPressed: () => _audioService.toggle(),
                ),
                IconButton(
                  tooltip: StringsAr.stopPlayback,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => _audioService.stop(),
                ),
              ],
            ),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AudioPlayerScreen(service: _audioService),
                ),
              );
            },
          ),
        ),
        );
      },
    );
  }

  Widget _buildList() {
    final items = _visibleItems;
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadItems,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: 300,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.folder_open_rounded,
                      size: 64,
                      color: AppColors.babyBlueDark,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _query.isEmpty
                          ? StringsAr.emptyLibrary
                          : StringsAr.searchNoResults,
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadItems,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          return Card(
            elevation: 0,
            color: AppColors.card,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: AppColors.babyBlue),
            ),
            child: ListTile(
              leading: _buildLeading(item),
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
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: StringsAr.share,
                    icon: const Icon(Icons.share_rounded),
                    onPressed: () => _shareItem(item),
                  ),
                  IconButton(
                    tooltip: StringsAr.openWith,
                    icon: const Icon(Icons.open_in_new_rounded),
                    onPressed: () => _openItem(item),
                  ),
                  IconButton(
                    tooltip: StringsAr.delete,
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () => _deleteItem(item),
                  ),
                ],
              ),
              onTap: () => _openPlayer(item),
            ),
          );
        },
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

  /// شارة مدة صغيرة (مثل 03:32) فوق أيقونة النوع — للفيديو والصوت
  /// فقط، وعند توفر المدة من نتيجة التحليل.
  Widget _buildMediaTile(DownloadItem item) {
    final duration = item.durationSeconds;
    if (duration == null) return _buildTypeIcon(item.mediaType);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _buildTypeIcon(item.mediaType),
        Positioned(
          right: -4,
          bottom: -4,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              Formatters.formatDuration(duration),
              style: const TextStyle(fontSize: 9, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }

  /// الصورة المصغّرة: للصور يُعرض الملف نفسه؛ للفيديو/الصوت أيقونة
  /// النوع مع شارة المدة؛ وللصورة المصغّرة من التحليل (إن وُجدت)
  /// تُستخدم كبديل عند غياب الملف.
  Widget _buildLeading(DownloadItem item) {
    if (item.mediaType == MediaType.image) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.file(
          File(item.resolvedFilePath),
          width: 44,
          height: 44,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _buildThumbnailOrIcon(item),
        ),
      );
    }
    return _buildMediaTile(item);
  }

  Widget _buildThumbnailOrIcon(DownloadItem item) {
    final thumbnail = item.thumbnail;
    if (thumbnail == null || thumbnail.isEmpty) {
      return _buildMediaTile(item);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.network(
        thumbnail,
        width: 44,
        height: 44,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _buildMediaTile(item),
      ),
    );
  }
}
