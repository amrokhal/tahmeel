import 'dart:io';

import 'package:video_player/video_player.dart';

/// متحكم تشغيل وهمي للاختبارات: لا يلمس أي قناة منصة، بل يحدّث
/// `value` مباشرة. يُستخدم عبر مصنع `VideoPlayerControllerFactory`
/// القابل للحقن في شاشات التشغيل وخدمة الصوت.
///
/// يسمح بضبط المدة الأولية، وفشل التهيئة عمدًا (لاختبار حالة الخطأ).
class FakeVideoPlayerController extends VideoPlayerController {
  FakeVideoPlayerController({
    this._initialDuration = const Duration(minutes: 3, seconds: 32),
    this.failInitialize = false,
  }) : super.file(File('fake.mp4'));

  final Duration _initialDuration;
  final bool failInitialize;

  bool initializeCalled = false;
  bool playCalled = false;
  bool pauseCalled = false;
  final List<Duration> seekPositions = <Duration>[];
  final List<double> speeds = <double>[];
  bool disposed = false;

  @override
  Future<void> initialize() async {
    initializeCalled = true;
    if (failInitialize) {
      throw Exception('fake init failure');
    }
    value = VideoPlayerValue(
      duration: _initialDuration,
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async {
    playCalled = true;
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    pauseCalled = true;
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    seekPositions.add(position);
    value = value.copyWith(position: position);
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    speeds.add(speed);
    value = value.copyWith(playbackSpeed: speed);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await super.dispose();
  }
}
