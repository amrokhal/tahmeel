import 'dart:async';
import 'dart:io';

import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../db/app_database.dart';
import '../l10n/strings_ar.dart';
import '../models/download_item.dart';
import '../services/audio_player_service.dart';
import '../services/download_manager.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

enum _PlayerState { loading, ready, missingFile, error }

const List<double> _speedOptions = <double>[0.5, 1.0, 1.5, 2.0];

/// مشغّل الفيديو المدمج: تشغيل/إيقاف، شريط تقدّم مع الوقت الحالي
/// والإجمالي، ملء الشاشة، سرعات تشغيل 0.5x/1x/1.5x/2x.
///
/// - الملف غير الموجود يعرض رسالة عربية مع زر لحذف السجل القديم.
/// - فشل التهيئة (ملف تالف مثلًا) يعرض رسالة خطأ عربية.
/// - المتحكم يُنشأ عبر مصنع قابل للحقن (للاختبارات) ويُتخلص منه
///   عند الخروج؛ وضع ملء الشاشة يُستعاد عند الخروج.
class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({
    super.key,
    required this.item,
    this.database,
    this.downloadManager,
    this.controllerFactory,
    this.onDeleted,
  });

  final DownloadItem item;

  /// قاعدة البيانات — لازمة فقط لزر "حذف السجل" عند غياب الملف.
  final AppDatabase? database;

  /// مدير التحميلات — عند توفره يُحذف السجل عبره (ذاكرة + قاعدة)
  /// حتى لا يعيد تحميلٌ لاحق في المكتبة إظهار السجل المحذوف.
  final DownloadManager? downloadManager;

  final VideoPlayerControllerFactory? controllerFactory;

  /// يُستدعى بعد حذف السجل (حتى تُحدّث المكتبة نفسها).
  final VoidCallback? onDeleted;

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  VideoPlayerController? _controller;
  _PlayerState _state = _PlayerState.loading;
  bool _isFullscreen = false;
  bool _controlsVisible = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final file = File(widget.item.resolvedFilePath);
    bool exists = false;
    try {
      exists = await file.exists();
    } catch (_) {
      exists = false;
    }
    if (!mounted) return;
    if (!exists) {
      setState(() => _state = _PlayerState.missingFile);
      return;
    }
    final factory =
        widget.controllerFactory ?? VideoPlayerController.file;
    final controller = factory(file);
    _controller = controller;
    try {
      await controller.initialize();
    } catch (_) {
      if (!mounted) return;
      setState(() => _state = _PlayerState.error);
      return;
    }
    if (!mounted) return;
    controller.addListener(_onControllerChanged);
    setState(() => _state = _PlayerState.ready);
    try {
      await controller.play();
    } catch (_) {
      // تجاهل — زر التشغيل يبقى متاحًا للمستخدم.
    }
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (_isFullscreen) {
      _restoreSystemUi();
    }
    final controller = _controller;
    if (controller != null) {
      controller.removeListener(_onControllerChanged);
      unawaited(controller.dispose());
    }
    super.dispose();
  }

  Future<void> _toggleFullscreen() async {
    final next = !_isFullscreen;
    setState(() => _isFullscreen = next);
    if (next) {
      try {
        await SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.immersiveSticky,
        );
        await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } catch (_) {
        // بيئة بلا منصة (اختبارات) — التخطيط يتبدل على أي حال.
      }
    } else {
      await _restoreSystemUi();
    }
  }

  Future<void> _restoreSystemUi() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } catch (_) {
      // تجاهل.
    }
  }

  Future<void> _togglePlayPause() async {
    final controller = _controller;
    if (controller == null || !_stateIsReady) return;
    try {
      if (controller.value.isPlaying) {
        await controller.pause();
      } else {
        await controller.play();
      }
    } catch (_) {
      // تجاهل — الحالة تُعرض كما هي.
    }
  }

  bool get _stateIsReady => _state == _PlayerState.ready;

  Future<void> _seekTo(double milliseconds) async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.seekTo(
        Duration(milliseconds: milliseconds.round()),
      );
    } catch (_) {
      // تجاهل.
    }
  }

  Future<void> _setSpeed(double speed) async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.setPlaybackSpeed(speed);
    } catch (_) {
      // تجاهل.
    }
    if (mounted) setState(() {});
  }

  Future<void> _share() async {
    final file = File(widget.item.resolvedFilePath);
    bool exists = false;
    try {
      exists = await file.exists();
    } catch (_) {
      exists = false;
    }
    if (!exists || !mounted) return;
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: widget.item.title),
    );
  }

  Future<void> _deleteStaleRecord() async {
    final manager = widget.downloadManager;
    if (manager != null) {
      try {
        await manager.removeDownload(widget.item.id);
      } catch (_) {
        // تجاهل — السجل قد يكون حُذف بالفعل.
      }
      widget.onDeleted?.call();
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final database = widget.database;
    if (database == null) return;
    try {
      await database.deleteDownload(widget.item.id);
    } catch (_) {
      // تجاهل — السجل قد يكون حُذف بالفعل.
    }
    widget.onDeleted?.call();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _isFullscreen ? Colors.black : null,
      appBar: _isFullscreen
          ? null
          : AppBar(
              title: Text(
                widget.item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                IconButton(
                  tooltip: StringsAr.share,
                  icon: const Icon(Icons.share_rounded),
                  onPressed: _share,
                ),
              ],
            ),
      body: switch (_state) {
        _PlayerState.loading => const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text(StringsAr.loadingMedia),
            ],
          ),
        ),
        _PlayerState.missingFile => _buildMessage(
          icon: Icons.video_file_outlined,
          message: StringsAr.fileNotFound,
          actionLabel: widget.database == null
              ? null
              : StringsAr.deleteRecord,
          onAction: widget.database == null ? null : _deleteStaleRecord,
        ),
        _PlayerState.error => _buildMessage(
          icon: Icons.error_outline_rounded,
          message: StringsAr.playerError,
        ),
        _PlayerState.ready => _buildPlayer(),
      },
    );
  }

  Widget _buildMessage({
    required IconData icon,
    required String message,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: AppColors.babyBlueDark),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(actionLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPlayer() {
    final controller = _controller!;
    final value = controller.value;
    final durationMs = value.duration.inMilliseconds.toDouble();
    final positionMs = value.position.inMilliseconds
        .toDouble()
        .clamp(0.0, durationMs > 0 ? durationMs : 0.0)
        .toDouble();
    return Column(
      children: [
        Expanded(
          child: Container(
            color: Colors.black,
            child: GestureDetector(
              onTap: () =>
                  setState(() => _controlsVisible = !_controlsVisible),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Center(
                    child: AspectRatio(
                      aspectRatio: value.aspectRatio == 0
                          ? 16 / 9
                          : value.aspectRatio,
                      child: VideoPlayer(controller),
                    ),
                  ),
                  if (_controlsVisible)
                    IconButton(
                      tooltip: value.isPlaying
                          ? StringsAr.pause
                          : StringsAr.play,
                      iconSize: 64,
                      color: Colors.white,
                      icon: Icon(
                        value.isPlaying
                            ? Icons.pause_circle_filled_rounded
                            : Icons.play_circle_filled_rounded,
                      ),
                      onPressed: _togglePlayPause,
                    ),
                ],
              ),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    Formatters.formatDuration(
                      value.position.inSeconds.toDouble(),
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      value: durationMs > 0 ? positionMs : 0.0,
                      min: 0,
                      max: durationMs > 0 ? durationMs : 1.0,
                      onChanged: _seekTo,
                    ),
                  ),
                  Text(
                    Formatters.formatDuration(
                      value.duration.inSeconds.toDouble(),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: value.isPlaying
                        ? StringsAr.pause
                        : StringsAr.play,
                    icon: Icon(
                      value.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                    onPressed: _togglePlayPause,
                  ),
                  PopupMenuButton<double>(
                    tooltip: StringsAr.playbackSpeed,
                    icon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.speed_rounded),
                        const SizedBox(width: 4),
                        Text('${value.playbackSpeed}x'),
                      ],
                    ),
                    onSelected: _setSpeed,
                    itemBuilder: (context) => _speedOptions
                        .map(
                          (speed) => PopupMenuItem<double>(
                            value: speed,
                            child: Text('${speed}x'),
                          ),
                        )
                        .toList(),
                  ),
                  IconButton(
                    tooltip: _isFullscreen
                        ? StringsAr.exitFullscreen
                        : StringsAr.fullscreen,
                    icon: Icon(
                      _isFullscreen
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                    ),
                    onPressed: _toggleFullscreen,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
