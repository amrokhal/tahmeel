import 'package:downloader/l10n/strings_ar.dart';
import 'package:downloader/screens/home_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

void main() {
  testWidgets('الرئيسية تعرض الشعار والحقل والأزرار والحالات الفارغة', (
    WidgetTester tester,
  ) async {
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(
        HomeScreen(
          downloadManager: env.manager,
          database: env.database,
          ytdlpService: env.service,
          onGoToDownloads: () {},
        ),
      ),
    );
    await tester.pump();
    await flushRealAsync(tester);

    expect(find.text(StringsAr.appName), findsWidgets);
    expect(find.text(StringsAr.appTagline), findsOneWidget);
    expect(find.text(StringsAr.pasteLinkHint), findsOneWidget);
    expect(find.text(StringsAr.pasteButton), findsOneWidget);
    expect(find.text(StringsAr.analyzeButton), findsOneWidget);
    expect(find.text(StringsAr.noActiveDownloads), findsOneWidget);
    expect(find.text(StringsAr.noDownloadsYet), findsOneWidget);
    // اتجاه RTL مفعّل.
    expect(
      find.byWidgetPredicate(
        (w) => w is Directionality && w.textDirection == TextDirection.rtl,
      ),
      findsWidgets,
    );
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('تحليل بلا رابط يعرض خطأ', (WidgetTester tester) async {
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(
        HomeScreen(
          downloadManager: env.manager,
          database: env.database,
          ytdlpService: env.service,
          onGoToDownloads: () {},
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text(StringsAr.analyzeButton));
    await tester.pump();
    expect(find.text(StringsAr.errorInvalidLink), findsOneWidget);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('رابط في الحافظة يظهر شريط الاكتشاف', (
    WidgetTester tester,
  ) async {
    // قناة المنصة بلا معالج في اختبارات الواجهة: استدعاء Clipboard
    // الحقيقي يتوقف للأبد. نحاكي الحافظة عبر معالج رسائل.
    String? clipboardText;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall call) async {
        switch (call.method) {
          case 'Clipboard.getData':
            return clipboardText == null
                ? null
                : <String, dynamic>{'text': clipboardText};
          case 'Clipboard.setData':
            clipboardText =
                (call.arguments as Map)['text'] as String?;
            return null;
          default:
            return null;
        }
      },
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await Clipboard.setData(
      const ClipboardData(text: 'https://www.tiktok.com/@u/video/1'),
    );
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(
        HomeScreen(
          downloadManager: env.manager,
          database: env.database,
          ytdlpService: env.service,
          onGoToDownloads: () {},
        ),
      ),
    );
    await tester.pump();
    await flushRealAsync(tester);
    expect(find.text(StringsAr.clipboardDetected), findsOneWidget);
    expect(find.text(StringsAr.useClipboardLink), findsOneWidget);
    // زر الاستخدام يملأ الحقل بالرابط.
    await tester.tap(find.text(StringsAr.useClipboardLink));
    await tester.pump();
    expect(
      find.widgetWithText(TextField, 'https://www.tiktok.com/@u/video/1'),
      findsOneWidget,
    );
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });
}
