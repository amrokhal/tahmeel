import 'dart:io';

import 'package:downloader/models/download_item.dart';
import 'package:downloader/screens/audio_player_screen.dart';
import 'package:downloader/services/audio_player_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../audio_player_service_test.dart' show audioItem;
import '../fakes/fake_video_player_controller.dart';
import '../test_helpers.dart';

void main() {
  late Directory tempDir;
  late List<File> files;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tahmeel_audio_ui_');
    files = <File>[];
    for (var i = 0; i < 2; i++) {
      final file = File('${tempDir.path}/track$i.mp3');
      await file.writeAsBytes(const <int>[0, 1, 2, 3]);
      files.add(file);
    }
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  Future<AudioPlayerService> playingService() async {
    final service = AudioPlayerService(
      controllerFactory: (_) => FakeVideoPlayerController(),
    );
    await service.playQueue(<DownloadItem>[
      audioItem(id: 'a1', title: 'مقطع واحد', path: files[0].path),
      audioItem(id: 'a2', title: 'مقطع اثنان', path: files[1].path),
    ], 0);
    return service;
  }

  testWidgets('شاشة الصوت تعرض العنوان وأدوات التحكم', (
    WidgetTester tester,
  ) async {
    // فحص وجود الملف عمل قرص حقيقي — يلزم منطقة async الحقيقية.
    final service = await runRealAsync(tester, playingService);
    await tester.pumpWidget(
      wrapForTest(AudioPlayerScreen(service: service)),
    );
    await tester.pump();

    expect(find.text('مقطع واحد'), findsOneWidget);
    expect(find.text('03:32'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
    expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
    expect(find.byIcon(Icons.pause_circle_filled_rounded), findsOneWidget);
    service.dispose();
  });

  testWidgets('زر التالي ينتقل إلى المقطع التالي', (WidgetTester tester) async {
    final service = await runRealAsync(tester, playingService);
    await tester.pumpWidget(
      wrapForTest(AudioPlayerScreen(service: service)),
    );
    await tester.pump();

    await tester.tap(find.byIcon(Icons.skip_next_rounded));
    await tester.pump();
    expect(find.text('مقطع اثنان'), findsOneWidget);
    service.dispose();
  });

  testWidgets('زر التشغيل/الإيقاف يبدّل الحالة', (WidgetTester tester) async {
    final service = await runRealAsync(tester, playingService);
    await tester.pumpWidget(
      wrapForTest(AudioPlayerScreen(service: service)),
    );
    await tester.pump();

    await tester.tap(find.byIcon(Icons.pause_circle_filled_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.play_circle_filled_rounded), findsOneWidget);
    service.dispose();
  });
}
