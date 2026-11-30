import 'dart:io';
import 'dart:typed_data';

import 'package:downloader/l10n/strings_ar.dart';
import 'package:downloader/models/download_item.dart';
import 'package:downloader/screens/image_viewer_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

/// صورة PNG صالحة 1×1 (شفافة) لاختبار العرض الفعلي للملف.
final Uint8List _onePixelPng = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

DownloadItem imageItem({required String id, required String path}) =>
    DownloadItem(
      id: id,
      url: 'https://example.com/$id',
      title: 'صورة $id',
      platform: 'Instagram',
      mediaType: MediaType.image,
      formatId: 'image',
      qualityLabel: '1080x1080',
      outputPath: '/tmp',
      filePath: path,
      status: DownloadStatus.completed,
      createdAt: DateTime(2026, 11, 29, 20, 0),
    );

void main() {
  late Directory tempDir;
  late List<File> files;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tahmeel_images_');
    files = <File>[];
    for (var i = 0; i < 3; i++) {
      final file = File('${tempDir.path}/img$i.png');
      await file.writeAsBytes(_onePixelPng);
      files.add(file);
    }
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  List<DownloadItem> images() => <DownloadItem>[
    imageItem(id: 'i1', path: files[0].path),
    imageItem(id: 'i2', path: files[1].path),
    imageItem(id: 'i3', path: files[2].path),
  ];

  testWidgets('عارض الصور يعرض الصورة الأولى والعدّاد', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      wrapForTest(ImageViewerScreen(images: images(), initialIndex: 0)),
    );
    await tester.pump();

    expect(find.text('صورة i1'), findsOneWidget);
    expect(find.text(StringsAr.imageCounter(1, 3)), findsOneWidget);
    // التكبير (InteractiveViewer) لا يُبنى إلا بعد نقرة مزدوجة،
    // حتى لا يسرق السحب الأفقي من PageView.
    expect(find.byType(InteractiveViewer), findsNothing);
    expect(find.byIcon(Icons.share_rounded), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
  });

  testWidgets('التمرير ينقل إلى الصورة التالية', (WidgetTester tester) async {
    await tester.pumpWidget(
      wrapForTest(ImageViewerScreen(images: images(), initialIndex: 0)),
    );
    await tester.pump();

    // التطبيق RTL: الصفحة التالية في اتجاه اليمين (سحب موجب).
    await tester.drag(find.byType(PageView), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(find.text('صورة i2'), findsOneWidget);
    expect(find.text(StringsAr.imageCounter(2, 3)), findsOneWidget);
  });

  testWidgets('حذف صورة يزيلها من القائمة ويحذف ملفها وسجلها', (
    WidgetTester tester,
  ) async {
    final db = await runRealAsync(tester, () async {
      final database = await openTestDatabase();
      for (final item in images()) {
        await database.insertDownload(item);
      }
      return database;
    });
    await tester.pumpWidget(
      wrapForTest(
        ImageViewerScreen(images: images(), initialIndex: 0, database: db),
      ),
    );
    await tester.pump();

    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pump();
    expect(find.text(StringsAr.deleteConfirmTitle), findsOneWidget);
    await tester.tap(find.text(StringsAr.confirmDelete));
    await tester.pump();
    // سلسلة الحذف (فحص ملف + حذف ملف + حذف سجل) تحتاج عدة دورات.
    await flushRealAsyncChain(tester);

    // بقيت صورتان، والعرض انتقل إلى التالية.
    expect(find.text(StringsAr.imageCounter(1, 2)), findsOneWidget);
    final fileGone = await runRealAsync(tester, () => files[0].exists());
    expect(fileGone, isFalse);
    final gone = await runRealAsync(tester, () => db.getDownload('i1'));
    expect(gone, isNull);
    await tester.runAsync(db.close);
  });

  testWidgets('زر التكبير يدخل وضع التكبير ويخرج منه', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      wrapForTest(ImageViewerScreen(images: images(), initialIndex: 0)),
    );
    await tester.pump();
    expect(find.byType(InteractiveViewer), findsNothing);

    // زر التكبير يدخل وضع التكبير.
    await tester.tap(find.byIcon(Icons.zoom_in_rounded));
    await tester.pump();
    expect(find.byType(InteractiveViewer), findsOneWidget);

    // زر التصغير يعيد الصورة إلى حجمها.
    await tester.tap(find.byIcon(Icons.zoom_out_rounded));
    await tester.pump();
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets('حذف الصورة الوحيدة يغلق العارض', (WidgetTester tester) async {
    final db = await runRealAsync(tester, openTestDatabase);
    await tester.pumpWidget(
      wrapForTest(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ImageViewerScreen(
                      images: images().sublist(0, 1),
                      initialIndex: 0,
                      database: db,
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('صورة i1'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pump();
    await tester.tap(find.text(StringsAr.confirmDelete));
    await tester.pump();
    // الحذف (ملف + سجل) يكتمل قبل إغلاق العارض.
    await flushRealAsyncChain(tester);
    await tester.pumpAndSettle();
    // عاد إلى الشاشة السابقة.
    expect(find.text('open'), findsOneWidget);
    expect(find.text('صورة i1'), findsNothing);
    await tester.runAsync(db.close);
  });
}
