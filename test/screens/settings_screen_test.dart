import 'package:downloader/l10n/strings_ar.dart';
import 'package:downloader/screens/settings_screen.dart';
import 'package:downloader/services/ytdlp_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test_helpers.dart';

void main() {
  testWidgets('الإعدادات تعرض المجلد والجودة والتحديث وحول التطبيق', (
    WidgetTester tester,
  ) async {
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(
        SettingsScreen(
          database: env.database,
          ytdlpService: env.service,
          downloadManager: env.manager,
        ),
      ),
    );
    await tester.pump();
    await flushRealAsync(tester);

    // مجلد الحفظ يعرض المسار الحقيقي المُستخدم (من المدير)، لا تسمية
    // ثابتة (المرحلة 7).
    expect(find.text(env.manager.downloadsDir), findsOneWidget);
    expect(find.text(StringsAr.bestQuality), findsOneWidget);
    expect(find.text(StringsAr.updateYtdlp), findsWidgets);
    expect(find.text(StringsAr.clearHistory), findsWidgets);
    // قسم "حول التطبيق" أسفل الشاشة (قسم التزامن الجديد دفعه للأسفل)
    // وListView يبني العناصر المرئية فقط — نمرّر إليه أولًا.
    await tester.scrollUntilVisible(
      find.text(StringsAr.aboutText),
      200,
    );
    expect(find.text(StringsAr.aboutText), findsOneWidget);
    expect(find.textContaining(StringsAr.versionValue), findsOneWidget);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('زر تحديث yt-dlp يعرض نتيجة النجاح', (
    WidgetTester tester,
  ) async {
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(
        SettingsScreen(
          database: env.database,
          ytdlpService: env.service,
          downloadManager: env.manager,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(
      find.widgetWithText(ElevatedButton, StringsAr.updateYtdlp),
    );
    await tester.pump();
    await flushRealAsync(tester);
    expect(env.service.updateCalled, isTrue);
    expect(find.text(StringsAr.updateYtdlpDone), findsOneWidget);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('تحديث yt-dlp عندما تكون محدثة يعرض "محدثة بالفعل"', (
    WidgetTester tester,
  ) async {
    final env = await runRealAsync(
      tester,
      () => buildTestManager(updateResult: false),
    );
    await tester.pumpWidget(
      wrapForTest(
        SettingsScreen(
          database: env.database,
          ytdlpService: env.service,
          downloadManager: env.manager,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(
      find.widgetWithText(ElevatedButton, StringsAr.updateYtdlp),
    );
    await tester.pump();
    await flushRealAsync(tester);
    expect(env.service.updateCalled, isTrue);
    expect(find.text(StringsAr.updateYtdlpAlreadyLatest), findsOneWidget);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('فشل تحديث yt-dlp يعرض رسالة الفشل', (
    WidgetTester tester,
  ) async {
    final env = await runRealAsync(
      tester,
      () => buildTestManager(
        updateError: const YtdlpException('تعذّر تحديث أداة التحميل'),
      ),
    );
    await tester.pumpWidget(
      wrapForTest(
        SettingsScreen(
          database: env.database,
          ytdlpService: env.service,
          downloadManager: env.manager,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(
      find.widgetWithText(ElevatedButton, StringsAr.updateYtdlp),
    );
    await tester.pump();
    await flushRealAsync(tester);
    expect(env.service.updateCalled, isTrue);
    expect(find.text(StringsAr.updateYtdlpFailed), findsOneWidget);
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('تغيير الجودة الافتراضية يُحفظ في قاعدة البيانات', (
    WidgetTester tester,
  ) async {
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(
        SettingsScreen(
          database: env.database,
          ytdlpService: env.service,
          downloadManager: env.manager,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('default_quality_dropdown')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('720p'));
    await tester.pump();
    await flushRealAsync(tester);
    final saved = await runRealAsync(tester, () => env.database.getSetting('default_quality'),
    );
    expect(saved, '720');
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });

  testWidgets('تغيير حد التحميلات المتزامنة يُحفظ ويُطبَّق', (
    WidgetTester tester,
  ) async {
    final env = await runRealAsync(tester, buildTestManager);
    await tester.pumpWidget(
      wrapForTest(
        SettingsScreen(
          database: env.database,
          ytdlpService: env.service,
          downloadManager: env.manager,
        ),
      ),
    );
    await tester.pump();
    await flushRealAsync(tester);
    expect(find.text(StringsAr.maxConcurrentDownloads), findsWidgets);
    await tester.tap(
      find.byKey(const ValueKey('max_concurrent_dropdown')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('5').last);
    await tester.pump();
    await flushRealAsync(tester);
    expect(env.manager.maxConcurrent, 5);
    final saved = await runRealAsync(
      tester,
      () => env.database.getSetting('max_concurrent'),
    );
    expect(saved, '5');
    await env.service.dispose();
    await tester.runAsync(env.database.close);
  });
}
