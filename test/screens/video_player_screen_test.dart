import 'dart:io';

import 'package:downloader/l10n/strings_ar.dart';
import 'package:downloader/models/download_item.dart';
import 'package:downloader/screens/video_player_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fakes/fake_video_player_controller.dart';
import '../test_helpers.dart';

DownloadItem videoItem({required String path}) => DownloadItem(
  id: 'v1',
  url: 'https://example.com/v1',
  title: 'فيديو تجريبي',
  platform: 'YouTube',
  mediaType: MediaType.video,
  formatId: '137+140',
  qualityLabel: '1080p',
  outputPath: '/tmp',
  filePath: path,
  fileSize: 42 * 1024 * 1024,
  status: DownloadStatus.completed,
  createdAt: DateTime(2026, 11, 29, 20, 0),
);

void main() {
  late Directory tempDir;
  late File videoFile;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tahmeel_video_');
    videoFile = File('${tempDir.path}/video.mp4');
    await videoFile.writeAsBytes(const <int>[0, 1, 2, 3]);
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  testWidgets('مشغّل الفيديو يعرض الفيديو وأدوات التحكم', (
    WidgetTester tester,
  ) async {
    FakeVideoPlayerController? created;
    await tester.pumpWidget(
      wrapForTest(
        VideoPlayerScreen(
          item: videoItem(path: videoFile.path),
          controllerFactory: (_) {
            created = FakeVideoPlayerController();
            return created!;
          },
        ),
      ),
    );
    await tester.pump();
    await flushRealAsync(tester);

    expect(created?.initializeCalled, isTrue);
    // الوقت الحالي والإجمالي ظاهران.
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('03:32'), findsOneWidget);
    // شريط التقدّم وزر السرعة وزر ملء الشاشة.
    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('1.0x'), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
    // التشغيل التلقائي بدأ.
    expect(created?.playCalled, isTrue);
  });

  testWidgets('زر التشغيل/الإيقاف يبدّل الحالة', (WidgetTester tester) async {
    await tester.pumpWidget(
      wrapForTest(
        VideoPlayerScreen(
          item: videoItem(path: videoFile.path),
          controllerFactory: (_) => FakeVideoPlayerController(),
        ),
      ),
    );
    await tester.pump();
    await flushRealAsync(tester);

    // في البداية يعمل: أيقونة الإيقاف ظاهرة.
    expect(find.byIcon(Icons.pause_circle_filled_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.pause_circle_filled_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.play_circle_filled_rounded), findsOneWidget);
  });

  testWidgets('زر ملء الشاشة يبدّل الوضع', (WidgetTester tester) async {
    await tester.pumpWidget(
      wrapForTest(
        VideoPlayerScreen(
          item: videoItem(path: videoFile.path),
          controllerFactory: (_) => FakeVideoPlayerController(),
        ),
      ),
    );
    await tester.pump();
    await flushRealAsync(tester);

    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.fullscreen_rounded));
    await tester.pump();
    // في ملء الشاشة يختفي شريط التطبيق ويظهر زر الخروج.
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);
    expect(find.text('فيديو تجريبي'), findsNothing);
    await tester.tap(find.byIcon(Icons.fullscreen_exit_rounded));
    await tester.pump();
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
  });

  testWidgets('ملف غير موجود يعرض رسالة وزر حذف السجل', (
    WidgetTester tester,
  ) async {
    final db = await runRealAsync(tester, openTestDatabase);
    await runRealAsync(
      tester,
      () => db.insertDownload(
        videoItem(path: '/tmp/does_not_exist_xyz.mp4'),
      ),
    );
    var deletedCalled = false;
    await tester.pumpWidget(
      wrapForTest(
        VideoPlayerScreen(
          item: videoItem(path: '/tmp/does_not_exist_xyz.mp4'),
          database: db,
          onDeleted: () => deletedCalled = true,
          controllerFactory: (_) => FakeVideoPlayerController(),
        ),
      ),
    );
    await tester.pump();
    await flushRealAsync(tester);

    expect(find.text(StringsAr.fileNotFound), findsOneWidget);
    expect(find.text(StringsAr.deleteRecord), findsOneWidget);
    await tester.tap(find.text(StringsAr.deleteRecord));
    await tester.pump();
    await flushRealAsync(tester);
    expect(deletedCalled, isTrue);
    final gone = await runRealAsync(tester, () => db.getDownload('v1'));
    expect(gone, isNull);
    await tester.runAsync(db.close);
  });

  testWidgets('فشل التهيئة يعرض رسالة خطأ', (WidgetTester tester) async {
    await tester.pumpWidget(
      wrapForTest(
        VideoPlayerScreen(
          item: videoItem(path: videoFile.path),
          controllerFactory: (_) =>
              FakeVideoPlayerController(failInitialize: true),
        ),
      ),
    );
    await tester.pump();
    await flushRealAsync(tester);

    expect(find.text(StringsAr.playerError), findsOneWidget);
  });
}
