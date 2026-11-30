import 'package:downloader/l10n/strings_ar.dart';
import 'package:downloader/models/download_item.dart';
import 'package:downloader/screens/library_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

DownloadItem completedItem({
  required String id,
  required String title,
  required MediaType type,
}) => DownloadItem(
  id: id,
  url: 'https://example.com/$id',
  title: title,
  platform: 'TikTok',
  mediaType: type,
  formatId: 'best',
  qualityLabel: '720p',
  outputPath: '/tmp/Tahmeel',
  fileSize: 1234567,
  status: DownloadStatus.completed,
  createdAt: DateTime(2026, 11, 29, 20, 0),
);

void main() {
  testWidgets('تبويبات المكتبة تعرض الملفات حسب النوع', (
    WidgetTester tester,
  ) async {
    final db = await runRealAsync(tester, () async {
      final database = await openTestDatabase();
      await database.insertDownload(
        completedItem(id: 'v1', title: 'فيديو واحد', type: MediaType.video),
      );
      await database.insertDownload(
        completedItem(id: 'a1', title: 'صوت واحد', type: MediaType.audio),
      );
      await database.insertDownload(
        completedItem(id: 'i1', title: 'صورة واحدة', type: MediaType.image),
      );
      return database;
    });
    await tester.pumpWidget(wrapForTest(LibraryScreen(database: db)));
    await tester.pump();
    await flushRealAsync(tester);

    expect(find.text('${StringsAr.videosTab} (1)'), findsOneWidget);
    expect(find.text('${StringsAr.audioTab} (1)'), findsOneWidget);
    expect(find.text('${StringsAr.imagesTab} (1)'), findsOneWidget);
    expect(find.text('فيديو واحد'), findsOneWidget);
    expect(find.text('صوت واحد'), findsNothing);

    await tester.tap(find.text('${StringsAr.audioTab} (1)'));
    // حركة انتقال TabBarView تحتاج إكمال الإطارات قبل بناء صفحة الصوت.
    await tester.pumpAndSettle();
    expect(find.text('صوت واحد'), findsOneWidget);
    expect(find.text('فيديو واحد'), findsNothing);
    await tester.runAsync(db.close);
  });

  testWidgets('البحث يصفّي النتائج', (WidgetTester tester) async {
    final db = await runRealAsync(tester, () async {
      final database = await openTestDatabase();
      await database.insertDownload(
        completedItem(id: 'v1', title: 'قطة مضحكة', type: MediaType.video),
      );
      await database.insertDownload(
        completedItem(id: 'v2', title: 'كلب يلعب', type: MediaType.video),
      );
      return database;
    });
    await tester.pumpWidget(wrapForTest(LibraryScreen(database: db)));
    await tester.pump();
    await flushRealAsync(tester);
    await tester.enterText(find.byType(TextField), 'قطة');
    await tester.pump();
    expect(find.text('قطة مضحكة'), findsOneWidget);
    expect(find.text('كلب يلعب'), findsNothing);
    await tester.enterText(find.byType(TextField), 'لا شيء هنا');
    await tester.pump();
    expect(find.text(StringsAr.searchNoResults), findsOneWidget);
    await tester.runAsync(db.close);
  });

  testWidgets('حذف ملف يطلب تأكيدًا ثم يزيله', (
    WidgetTester tester,
  ) async {
    final db = await runRealAsync(tester, () async {
      final database = await openTestDatabase();
      await database.insertDownload(
        completedItem(id: 'v1', title: 'فيديو للحذف', type: MediaType.video),
      );
      return database;
    });
    await tester.pumpWidget(wrapForTest(LibraryScreen(database: db)));
    await tester.pump();
    await flushRealAsync(tester);
    expect(find.text('فيديو للحذف'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pump();
    expect(find.text(StringsAr.deleteConfirmTitle), findsOneWidget);
    await tester.tap(find.text(StringsAr.confirmDelete));
    await tester.pump();
    // سلسلة الحذف (فحص ملف + حذف ملف + حذف سجل) تحتاج عدة دورات.
    await flushRealAsyncChain(tester);
    expect(find.text('فيديو للحذف'), findsNothing);
    final deleted = await runRealAsync(tester, () => db.getDownload('v1'));
    expect(deleted, isNull);
    await tester.runAsync(db.close);
  });
}
