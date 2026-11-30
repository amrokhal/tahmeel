import 'dart:io';

import 'package:downloader/l10n/strings_ar.dart';
import 'package:downloader/models/download_item.dart';
import 'package:downloader/screens/library_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fakes/fake_video_player_controller.dart';
import '../test_helpers.dart';

DownloadItem libItem({
  required String id,
  required String title,
  required MediaType type,
  int? fileSize,
  double? durationSeconds,
  DateTime? createdAt,
  String? filePath,
}) => DownloadItem(
  id: id,
  url: 'https://example.com/$id',
  title: title,
  platform: 'TikTok',
  mediaType: type,
  formatId: 'best',
  qualityLabel: '720p',
  outputPath: '/tmp/Tahmeel',
  filePath: filePath,
  fileSize: fileSize,
  durationSeconds: durationSeconds,
  status: DownloadStatus.completed,
  createdAt: createdAt ?? DateTime(2026, 11, 29, 20, 0),
);

void main() {
  testWidgets('تبويبات المكتبة تعرض عدّادات الأنواع', (
    WidgetTester tester,
  ) async {
    final db = await runRealAsync(tester, () async {
      final database = await openTestDatabase();
      await database.insertDownload(
        libItem(id: 'v1', title: 'فيديو 1', type: MediaType.video),
      );
      await database.insertDownload(
        libItem(id: 'v2', title: 'فيديو 2', type: MediaType.video),
      );
      await database.insertDownload(
        libItem(id: 'a1', title: 'صوت 1', type: MediaType.audio),
      );
      return database;
    });
    await tester.pumpWidget(wrapForTest(LibraryScreen(database: db)));
    await tester.pump();
    await flushRealAsync(tester);

    expect(find.text('${StringsAr.videosTab} (2)'), findsOneWidget);
    expect(find.text('${StringsAr.audioTab} (1)'), findsOneWidget);
    expect(find.text('${StringsAr.imagesTab} (0)'), findsOneWidget);
    await tester.runAsync(db.close);
  });

  testWidgets('الترتيب يغيّر ترتيب العرض', (WidgetTester tester) async {
    final db = await runRealAsync(tester, () async {
      final database = await openTestDatabase();
      await database.insertDownload(
        libItem(
          id: 'v1',
          title: 'أصغر',
          type: MediaType.video,
          fileSize: 1000,
          createdAt: DateTime(2026, 11, 29, 10, 0),
        ),
      );
      await database.insertDownload(
        libItem(
          id: 'v2',
          title: 'أكبر',
          type: MediaType.video,
          fileSize: 9000000,
          createdAt: DateTime(2026, 11, 29, 12, 0),
        ),
      );
      await database.insertDownload(
        libItem(
          id: 'v3',
          title: 'وسط',
          type: MediaType.video,
          fileSize: 50000,
          createdAt: DateTime(2026, 11, 29, 11, 0),
        ),
      );
      return database;
    });
    await tester.pumpWidget(wrapForTest(LibraryScreen(database: db)));
    await tester.pump();
    await flushRealAsync(tester);

    // الافتراضي: الأحدث أولًا (v2 ثم v3 ثم v1).
    final first = tester
        .widgetList(find.byType(ListTile))
        .map((w) => (w as ListTile).title as Text)
        .map((t) => t.data!)
        .toList();
    expect(first, <String>['أكبر', 'وسط', 'أصغر']);

    // غيّر إلى "الأكبر حجمًا" — الترتيب نفسه هنا (v2 الأكبر والأحدث).
    // غيّر إلى "الاسم": ترتيب أبجدي (أصغر، أكبر، وسط).
    await tester.tap(find.byIcon(Icons.sort_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text(StringsAr.sortByName));
    await tester.pump();
    final byName = tester
        .widgetList(find.byType(ListTile))
        .map((w) => (w as ListTile).title as Text)
        .map((t) => t.data!)
        .toList();
    expect(byName, <String>['أصغر', 'أكبر', 'وسط']);
    await tester.runAsync(db.close);
  });

  testWidgets('شارة المدة تظهر على بطاقة الفيديو', (WidgetTester tester) async {
    final db = await runRealAsync(tester, () async {
      final database = await openTestDatabase();
      await database.insertDownload(
        libItem(
          id: 'v1',
          title: 'فيديو بمدة',
          type: MediaType.video,
          durationSeconds: 212,
        ),
      );
      await database.insertDownload(
        libItem(id: 'v2', title: 'فيديو بلا مدة', type: MediaType.video),
      );
      return database;
    });
    await tester.pumpWidget(wrapForTest(LibraryScreen(database: db)));
    await tester.pump();
    await flushRealAsync(tester);

    expect(find.text('03:32'), findsOneWidget);
    await tester.runAsync(db.close);
  });

  testWidgets('السجلات القديمة بلا ملفات تُنظَّف بهدوء عند الفتح', (
    WidgetTester tester,
  ) async {
    final db = await runRealAsync(tester, () async {
      final database = await openTestDatabase();
      await database.insertDownload(
        libItem(
          id: 'v1',
          title: 'ملف مفقود',
          type: MediaType.video,
          filePath: '/tmp/does_not_exist_xyz.mp4',
        ),
      );
      return database;
    });
    await tester.pumpWidget(wrapForTest(LibraryScreen(database: db)));
    await tester.pump();
    await flushRealAsync(tester);
    // تنظيف السجلات يعمل في الخلفية بعد التحميل.
    await flushRealAsync(tester, 600);

    expect(find.text('ملف مفقود'), findsNothing);
    final gone = await runRealAsync(tester, () => db.getDownload('v1'));
    expect(gone, isNull);
    await tester.runAsync(db.close);
  });

  testWidgets('النقر على صوت يفتح المشغّل ويظهر المشغّل المصغّر', (
    WidgetTester tester,
  ) async {
    final tempDir = await runRealAsync(
      tester,
      () => Directory.systemTemp.createTemp('tahmeel_mini_'),
    );
    final audioFile = File('${tempDir.path}/song.mp3');
    audioFile.writeAsBytesSync(const <int>[0, 1, 2, 3]);
    final db = await runRealAsync(tester, () async {
      final database = await openTestDatabase();
      await database.insertDownload(
        libItem(
          id: 'a1',
          title: 'أغنية تجريبية',
          type: MediaType.audio,
          filePath: audioFile.path,
        ),
      );
      return database;
    });
    await tester.pumpWidget(
      wrapForTest(
        LibraryScreen(
          database: db,
          audioControllerFactory: (_) => FakeVideoPlayerController(),
        ),
      ),
    );
    await tester.pump();
    await flushRealAsync(tester);
    await tester.tap(find.text('${StringsAr.audioTab} (1)'));
    await tester.pumpAndSettle();
    expect(find.text('أغنية تجريبية'), findsOneWidget);

    // النقر على البطاقة يفتح شاشة الصوت الكاملة (فحص الملف عمل
    // قرص حقيقي — يلزم منطقة async الحقيقية قبل التأكيد).
    await tester.tap(find.text('أغنية تجريبية'));
    await flushRealAsync(tester);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);

    // الرجوع إلى المكتبة: المشغّل المصغّر ظاهر أسفل الشاشة.
    // (زر الرجوع في الشريط العلوي زر نظام؛ المحاكاة هنا بزر
    // الرجوع للنظام عبر handlePopRoute.)
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    expect(find.text('أغنية تجريبية'), findsWidgets);

    await tester.runAsync(db.close);
    await tester.runAsync(() => tempDir.delete(recursive: true));
  });

  testWidgets('النقر على صورة يفتح عارض الصور', (WidgetTester tester) async {
    final tempDir = await runRealAsync(
      tester,
      () => Directory.systemTemp.createTemp('tahmeel_img_'),
    );
    final imageFile = File('${tempDir.path}/pic.png');
    imageFile.writeAsBytesSync(const <int>[0, 1, 2, 3]);
    final db = await runRealAsync(tester, () async {
      final database = await openTestDatabase();
      await database.insertDownload(
        libItem(
          id: 'i1',
          title: 'صورة تجريبية',
          type: MediaType.image,
          filePath: imageFile.path,
        ),
      );
      return database;
    });
    await tester.pumpWidget(wrapForTest(LibraryScreen(database: db)));
    await tester.pump();
    await flushRealAsync(tester);
    await tester.tap(find.text('${StringsAr.imagesTab} (1)'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('صورة تجريبية'));
    await flushRealAsync(tester);
    await tester.pumpAndSettle();
    expect(find.text(StringsAr.imageCounter(1, 1)), findsOneWidget);
    // زر التكبير يدخل وضع التكبير داخل العارض.
    await tester.tap(find.byIcon(Icons.zoom_in_rounded));
    await tester.pump();
    expect(find.byType(InteractiveViewer), findsOneWidget);

    await tester.runAsync(db.close);
    await tester.runAsync(() => tempDir.delete(recursive: true));
  });
}
