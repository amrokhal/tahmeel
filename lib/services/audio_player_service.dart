import 'dart:async';
import 'dart:io';

import 'package:video_player/video_player.dart';

import 'package:material_ui/material_ui.dart';

import '../l10n/strings_ar.dart';
import '../models/download_item.dart';

/// دالة إنشاء متحكم تشغيل من ملف — قابلة للحقن في الاختبارات
/// (الافتراضي: `VideoPlayerController.file` الحقيقي).
typedef VideoPlayerControllerFactory =
    VideoPlayerController Function(File file);

/// خدمة تشغيل الصوت (مشغّل صوتي بقائمة انتظار).
///
/// تستخدم `video_player` نفسه لتشغيل ملفات الصوت (MP3/M4A) — يفكّ
/// ExoPlayer ترميز الصوت على أندرويد دون حاجة لاعتمادية صوت منفصلة
/// (جرّبنا `just_audio`: غير موجود في ذاكرة pub المحلية، وvideo_player
/// مثبّت ومُختبَر في المشروع فعلًا).
///
/// - قائمة الانتظار = ملفات الصوت في المكتبة (بالترتيب المعروض)؛
///   التالي/السابق يتنقلان داخلها.
/// - عند اكتمال مقطع ينتقل تلقائيًا إلى التالي، وإن كان الأخير يتوقف.
/// - السابق: إن تجاوز الموضع 3 ثوانٍ يعيد المقطع الحالي إلى البداية.
/// - كل استدعاءات المنصة محاطة بـ try/catch حتى لا يسقط التطبيق
///   عند ملف تالف أو متحكم غير جاهز.
class AudioPlayerService extends ChangeNotifier {
  AudioPlayerService({VideoPlayerControllerFactory? controllerFactory})
    : _controllerFactory =
          controllerFactory ?? VideoPlayerController.file;

  final VideoPlayerControllerFactory _controllerFactory;
  VideoPlayerController? _controller;
  List<DownloadItem> _queue = const <DownloadItem>[];
  int _currentIndex = -1;
  bool _hasError = false;
  String? _errorMessage;
  bool _disposed = false;

  List<DownloadItem> get queue => List.unmodifiable(_queue);

  DownloadItem? get current =>
      _currentIndex >= 0 && _currentIndex < _queue.length
      ? _queue[_currentIndex]
      : null;

  bool get hasCurrent => current != null;
  bool get isPlaying => _controller?.value.isPlaying ?? false;
  bool get isInitialized => _controller?.value.isInitialized ?? false;
  bool get hasError => _hasError;
  String? get errorMessage => _errorMessage;

  Duration get position => _controller?.value.position ?? Duration.zero;
  Duration get duration => _controller?.value.duration ?? Duration.zero;
  double get playbackSpeed => _controller?.value.playbackSpeed ?? 1.0;
  bool get hasNext => _currentIndex >= 0 && _currentIndex < _queue.length - 1;
  bool get hasPrevious => _currentIndex > 0;

  void _onControllerChanged() {
    if (_disposed) return;
    final value = _controller?.value;
    if (value != null && value.isCompleted && value.isInitialized) {
      // اكتمل المقطع: انتقل للتالي أو توقف عند الأخير.
      unawaited(_onTrackCompleted());
      return;
    }
    notifyListeners();
  }

  Future<void> _onTrackCompleted() async {
    if (hasNext) {
      await playQueue(_queue, _currentIndex + 1);
    } else {
      try {
        await _controller?.pause();
      } catch (_) {
        // تجاهل — المتحكم قد يكون غير جاهز.
      }
      notifyListeners();
    }
  }

  /// يشغّل قائمة انتظار من الموضع المحدد.
  Future<void> playQueue(List<DownloadItem> queue, int index) async {
    if (queue.isEmpty || index < 0 || index >= queue.length) return;
    await _disposeController();
    _queue = List.of(queue);
    _currentIndex = index;
    _hasError = false;
    _errorMessage = null;
    notifyListeners();

    final item = _queue[index];
    final file = File(item.resolvedFilePath);
    bool exists = false;
    try {
      exists = await file.exists();
    } catch (_) {
      exists = false;
    }
    if (!exists) {
      _hasError = true;
      _errorMessage = StringsAr.fileNotFound;
      notifyListeners();
      return;
    }
    final controller = _controllerFactory(file);
    _controller = controller;
    controller.addListener(_onControllerChanged);
    try {
      await controller.initialize();
    } catch (_) {
      _hasError = true;
      _errorMessage = StringsAr.playerError;
      notifyListeners();
      return;
    }
    if (_disposed || _controller != controller) return;
    try {
      await controller.play();
    } catch (_) {
      _hasError = true;
      _errorMessage = StringsAr.playerError;
    }
    notifyListeners();
  }

  Future<void> play() async {
    if (_controller == null) return;
    try {
      await _controller!.play();
    } catch (_) {
      _hasError = true;
      _errorMessage = StringsAr.playerError;
    }
    notifyListeners();
  }

  Future<void> pause() async {
    if (_controller == null) return;
    try {
      await _controller!.pause();
    } catch (_) {
      // تجاهل — لا شيء يُسمع أصلًا.
    }
    notifyListeners();
  }

  Future<void> toggle() async {
    if (isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  Future<void> seekTo(Duration position) async {
    if (_controller == null) return;
    try {
      await _controller!.seekTo(position);
    } catch (_) {
      // تجاهل.
    }
    notifyListeners();
  }

  Future<void> setSpeed(double speed) async {
    if (_controller == null) return;
    try {
      await _controller!.setPlaybackSpeed(speed);
    } catch (_) {
      // تجاهل.
    }
    notifyListeners();
  }

  Future<void> next() async {
    if (!hasNext) return;
    await playQueue(_queue, _currentIndex + 1);
  }

  Future<void> previous() async {
    if (position > const Duration(seconds: 3)) {
      await seekTo(Duration.zero);
      return;
    }
    if (!hasPrevious) return;
    await playQueue(_queue, _currentIndex - 1);
  }

  /// يوقف التشغيل ويفرّغ القائمة الحالية (لزر الإغلاق في المشغّل المصغّر).
  Future<void> stop() async {
    await _disposeController();
    _queue = const <DownloadItem>[];
    _currentIndex = -1;
    _hasError = false;
    _errorMessage = null;
    notifyListeners();
  }

  /// إن كان العنصر المحذوف هو الجاري تشغيله، أوقف التشغيل.
  Future<void> stopIfCurrent(String id) async {
    if (current?.id == id) await stop();
  }

  Future<void> _disposeController() async {
    final controller = _controller;
    _controller = null;
    if (controller == null) return;
    controller.removeListener(_onControllerChanged);
    try {
      await controller.dispose();
    } catch (_) {
      // تجاهل — المتحكم قد يكون غير مهيأ أصلًا.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_disposeController());
    super.dispose();
  }
}
