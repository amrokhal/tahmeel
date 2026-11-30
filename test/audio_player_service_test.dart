import 'dart:io';

import 'package:downloader/models/download_item.dart';
import 'package:downloader/services/audio_player_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes/fake_video_player_controller.dart';

DownloadItem audioItem({
  required String id,
  required String title,
  String path = '/tmp/nonexistent.mp3',
}) => DownloadItem(
  id: id,
  url: 'https://example.com/$id',
  title: title,
  platform: 'TikTok',
  mediaType: MediaType.audio,
  formatId: '140',
  qualityLabel: 'M4A',
  outputPath: '/tmp',
  filePath: path,
  status: DownloadStatus.completed,
  createdAt: DateTime(2026, 11, 29, 20, 0),
);

void main() {
  group('AudioPlayerService', () {
    late Directory tempDir;
    late List<File> files;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('tahmeel_audio_');
      files = <File>[];
      for (var i = 0; i < 3; i++) {
        final file = File('${tempDir.path}/track$i.mp3');
        await file.writeAsBytes(const <int>[0, 1, 2, 3]);
        files.add(file);
      }
    });

    tearDown(() async {
      await tempDir.delete(recursive: true);
    });

    List<DownloadItem> queue() => <DownloadItem>[
      audioItem(id: 'a1', title: 'مقطع واحد', path: files[0].path),
      audioItem(id: 'a2', title: 'مقطع اثنان', path: files[1].path),
      audioItem(id: 'a3', title: 'مقطع ثلاثة', path: files[2].path),
    ];

    test('playQueue يهيئ المتحكم ويشغّل المقطع الأول', () async {
      FakeVideoPlayerController? created;
      final service = AudioPlayerService(
        controllerFactory: (file) {
          created = FakeVideoPlayerController();
          return created!;
        },
      );
      await service.playQueue(queue(), 0);
      expect(service.current?.id, 'a1');
      expect(service.isInitialized, isTrue);
      expect(service.isPlaying, isTrue);
      expect(created?.initializeCalled, isTrue);
      expect(service.duration, const Duration(minutes: 3, seconds: 32));
      service.dispose();
    });

    test('play/pause يبدّلان حالة التشغيل', () async {
      final service = AudioPlayerService(
        controllerFactory: (_) => FakeVideoPlayerController(),
      );
      await service.playQueue(queue(), 0);
      expect(service.isPlaying, isTrue);
      await service.pause();
      expect(service.isPlaying, isFalse);
      await service.play();
      expect(service.isPlaying, isTrue);
      service.dispose();
    });

    test('next/previous يتنقلان داخل القائمة', () async {
      final service = AudioPlayerService(
        controllerFactory: (_) => FakeVideoPlayerController(),
      );
      await service.playQueue(queue(), 0);
      await service.next();
      expect(service.current?.id, 'a2');
      await service.next();
      expect(service.current?.id, 'a3');
      // الأخير: next لا يفعل شيئًا.
      await service.next();
      expect(service.current?.id, 'a3');
      await service.previous();
      expect(service.current?.id, 'a2');
      service.dispose();
    });

    test('previous من بداية المقطع يعيد إلى البداية لا إلى السابق', () async {
      FakeVideoPlayerController? created;
      final service = AudioPlayerService(
        controllerFactory: (_) {
          created = FakeVideoPlayerController();
          return created!;
        },
      );
      await service.playQueue(queue(), 1);
      // محاكاة موضع متقدم عبر المتحكم الوهمي.
      created!.value = created!.value.copyWith(
        position: const Duration(seconds: 30),
      );
      await service.previous();
      expect(service.current?.id, 'a2');
      expect(created!.seekPositions, contains(Duration.zero));
      service.dispose();
    });

    test('seekTo وsetSpeed يُمرَّران إلى المتحكم', () async {
      FakeVideoPlayerController? created;
      final service = AudioPlayerService(
        controllerFactory: (_) {
          created = FakeVideoPlayerController();
          return created!;
        },
      );
      await service.playQueue(queue(), 0);
      await service.seekTo(const Duration(seconds: 42));
      await service.setSpeed(1.5);
      expect(created!.seekPositions, contains(const Duration(seconds: 42)));
      expect(created!.speeds, contains(1.5));
      expect(service.playbackSpeed, 1.5);
      service.dispose();
    });

    test('ملف غير موجود يضع الخدمة في حالة خطأ دون انهيار', () async {
      final service = AudioPlayerService(
        controllerFactory: (_) => FakeVideoPlayerController(),
      );
      await service.playQueue(queue(), 0);
      // استبدال المسار بملف غير موجود.
      final missing = audioItem(id: 'mx', title: 'مفقود');
      await service.playQueue(<DownloadItem>[missing], 0);
      expect(service.hasError, isTrue);
      expect(service.current?.id, 'mx');
      service.dispose();
    });

    test('فشل التهيئة يضع الخدمة في حالة خطأ', () async {
      final service = AudioPlayerService(
        controllerFactory: (_) =>
            FakeVideoPlayerController(failInitialize: true),
      );
      await service.playQueue(queue(), 0);
      expect(service.hasError, isTrue);
      expect(service.isInitialized, isFalse);
      service.dispose();
    });

    test('stop يفرّغ القائمة ويتخلص من المتحكم', () async {
      FakeVideoPlayerController? created;
      final service = AudioPlayerService(
        controllerFactory: (_) {
          created = FakeVideoPlayerController();
          return created!;
        },
      );
      await service.playQueue(queue(), 0);
      await service.stop();
      expect(service.current, isNull);
      expect(created?.disposed, isTrue);
      service.dispose();
    });

    test('اكتمال المقطع ينتقل تلقائيًا إلى التالي', () async {
      FakeVideoPlayerController? created;
      final service = AudioPlayerService(
        controllerFactory: (_) {
          created = FakeVideoPlayerController();
          return created!;
        },
      );
      await service.playQueue(queue(), 0);
      // محاكاة اكتمال التشغيل عبر قيمة المتحكم.
      created!.value = created!.value.copyWith(isCompleted: true);
      // المستمع غير متزامن (unawaited) — أمهل دورة حدث.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(service.current?.id, 'a2');
      service.dispose();
    });
  });
}
