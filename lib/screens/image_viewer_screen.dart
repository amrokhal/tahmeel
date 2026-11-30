import 'dart:async';
import 'dart:io';

import 'package:share_plus/share_plus.dart';

import 'package:material_ui/material_ui.dart';

import '../db/app_database.dart';
import '../l10n/strings_ar.dart';
import '../models/download_item.dart';
import '../services/download_manager.dart';

/// عارض الصور بملء الشاشة: تكبير بالقرصتين (InteractiveViewer)،
/// وتمرّير بين صور القائمة نفسها (PageView)، مع مشاركة وحذف في
/// الشاشة نفسها.
///
/// الحذف يحذف الملف والسجل معًا، ويزيل الصورة من القائمة؛ إن فرغت
/// القائمة يغلق العارض (ويُعلم المكتبة عبر `onDeleted`).
class ImageViewerScreen extends StatefulWidget {
  const ImageViewerScreen({
    super.key,
    required this.images,
    required this.initialIndex,
    this.database,
    this.downloadManager,
    this.onDeleted,
  });

  final List<DownloadItem> images;
  final int initialIndex;

  /// قاعدة البيانات — لازمة لحذف السجل مع الملف.
  final AppDatabase? database;

  /// مدير التحميلات — عند توفره يُحذف السجل عبره (ذاكرة + قاعدة)
  /// حتى لا يعيد تحميلٌ لاحق في المكتبة إظهار الصورة المحذوفة.
  final DownloadManager? downloadManager;

  /// يُستدعى بعد أي حذف (حتى تُحدّث المكتبة نفسها).
  final VoidCallback? onDeleted;

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen> {
  late final PageController _pageController;
  late final TransformationController _transformationController;
  late List<DownloadItem> _images;
  late int _index;
  bool _isZoomed = false;

  @override
  void initState() {
    super.initState();
    _images = List.of(widget.images);
    _index = widget.initialIndex.clamp(0, _images.length - 1);
    _pageController = PageController(initialPage: _index);
    _transformationController = TransformationController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    _transformationController.dispose();
    super.dispose();
  }

  /// عند انتهاء التكبير/التصغير: إن عاد المقياس إلى 1 أخرج من
  /// وضع التكبير (يعود العرض إلى الصورة العادية فيسمح PageView
  /// بالتمرير من جديد).
  void _onInteractionEnd(ScaleEndDetails details) {
    final scale = _transformationController.value.getMaxScaleOnAxis();
    if (scale <= 1.01) {
      _transformationController.value = Matrix4.identity();
      if (_isZoomed) {
        setState(() => _isZoomed = false);
      }
    }
  }

  /// زر التكبير يبدّل التكبير: من 1 إلى 2.5 حول مركز الشاشة،
  /// أو العودة إلى 1. (نقرة مزدوجة لم تُستخدم: كاشفها يسرق
  /// السحب الأفقي من PageView، ومحاكاتها في الاختبارات غير موثوقة.)
  void _toggleZoom() {
    if (_isZoomed) {
      _transformationController.value = Matrix4.identity();
      setState(() => _isZoomed = false);
      return;
    }
    final size = MediaQuery.sizeOf(context);
    _transformationController.value =
        Matrix4.identity()
          ..translate(size.width / 2, size.height / 2)
          ..scale(2.5)
          ..translate(-size.width / 2, -size.height / 2);
    setState(() => _isZoomed = true);
  }

  /// تغيير الصفحة يعيد التكبير إلى 1 (لكل صورة تكبيرها الخاص).
  void _onPageChanged(int index) {
    _transformationController.value = Matrix4.identity();
    setState(() {
      _index = index;
      _isZoomed = false;
    });
  }

  DownloadItem get _current => _images[_index];

  Future<void> _shareCurrent() async {
    final file = File(_current.resolvedFilePath);
    bool exists = false;
    try {
      exists = await file.exists();
    } catch (_) {
      exists = false;
    }
    if (!exists || !mounted) return;
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: _current.title),
    );
  }

  Future<void> _deleteCurrent() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(StringsAr.deleteConfirmTitle),
        content: Text('${StringsAr.deleteConfirm}\n"${_current.title}"'),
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
    final item = _current;
    final wasLast = _images.length == 1;
    final deletedIndex = _index;
    // احذف الملف والسجل أولًا، ثم حدّث الواجهة — حتى لا تعيد
    // المكتبة (عبر onDeleted) تحميل سجلٍ ما زال موجودًا في القاعدة.
    await _deleteFileAndRecord(item);
    if (!mounted) return;
    widget.onDeleted?.call();
    if (wasLast) {
      // لا setState هنا: القائمة فرغت، وأي إعادة بناء أثناء
      // حركة الخروج المتحركة ستقرأ عنصرًا غير موجود. الخروج
      // نفسه يكفي؛ المكتبة أُعلمت عبر onDeleted.
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _images.removeAt(deletedIndex);
      if (_index >= _images.length) _index = _images.length - 1;
    });
    // بعد حذف صفحة في المنتصف، أبقِ العرض على الصورة التالية في
    // الموضع نفسه (أو السابقة إن حُذفت الأخيرة).
    _pageController.jumpToPage(_index);
  }

  Future<void> _deleteFileAndRecord(DownloadItem item) async {
    final file = File(item.resolvedFilePath);
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // تجاهل — الملف ربما حُذف من قبل.
    }
    final manager = widget.downloadManager;
    if (manager != null) {
      try {
        await manager.removeDownload(item.id);
      } catch (_) {
        // تجاهل.
      }
      return;
    }
    final database = widget.database;
    if (database == null) return;
    try {
      await database.deleteDownload(item.id);
    } catch (_) {
      // تجاهل.
    }
  }

  @override
  Widget build(BuildContext context) {
    // دفاعي: إن فرغت القائمة لأي سبب (حذف الصورة الأخيرة قبل
    // اكتمال حركة الخروج) لا يُبنى عنوان يشير إلى عنصر غير موجود.
    if (_images.isEmpty) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: SizedBox.shrink(),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _current.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              StringsAr.imageCounter(_index + 1, _images.length),
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _isZoomed ? StringsAr.zoomOut : StringsAr.zoomIn,
            icon: Icon(
              _isZoomed ? Icons.zoom_out_rounded : Icons.zoom_in_rounded,
            ),
            onPressed: _toggleZoom,
          ),
          IconButton(
            tooltip: StringsAr.share,
            icon: const Icon(Icons.share_rounded),
            onPressed: _shareCurrent,
          ),
          IconButton(
            tooltip: StringsAr.delete,
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: _deleteCurrent,
          ),
        ],
      ),
      body: PageView.builder(
        controller: _pageController,
        itemCount: _images.length,
        onPageChanged: _onPageChanged,
        itemBuilder: (context, index) {
          final item = _images[index];
          // الصورة العادية وحدها تسمح لـ PageView باستقبال السحب
          // الأفقي؛ InteractiveViewer يسرق السحب حتى مع
          // panEnabled=false (مُثبت باختبار)، لذلك لا يُبنى إلا
          // في وضع التكبير (زر التكبير في الشريط العلوي)، وعندها
          // يحرّك السحبُ الصورة المكبّرة نفسها.
          final image = Center(
            child: Image.file(
              File(item.resolvedFilePath),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.broken_image_rounded,
                    size: 72,
                    color: Colors.white54,
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      StringsAr.fileNotFound,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                ],
              ),
            ),
          );
          return _isZoomed
              ? InteractiveViewer(
                  transformationController: _transformationController,
                  minScale: 1.0,
                  maxScale: 4.0,
                  onInteractionEnd: _onInteractionEnd,
                  child: image,
                )
              : image;
        },
      ),
    );
  }
}
