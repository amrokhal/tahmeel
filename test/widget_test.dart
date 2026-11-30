// اختبار دخان للتطبيق الكامل: يعرض الاسم العربي والوصف وشريط التنقل،
// والتنقل بين التبويبات يعمل.
//
// ملاحظة: عمل قاعدة البيانات (sqflite_ffi) يتوقف في منطقة async
// المزيفة في testWidgets، لذلك يُفتح التطبيق داخل runAsync ويُغلق
// داخله أيضًا (انظر flushRealAsync في test_helpers.dart).

import 'dart:io';

import 'package:downloader/l10n/strings_ar.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_helpers.dart';

void main() {
  testWidgets('التطبيق يعرض اسم «تحميل» والوصف وشريط التنقل', (
    WidgetTester tester,
  ) async {
    final app = await runRealAsync(tester, buildTestApp);
    await tester.pumpWidget(app);
    await flushRealAsync(tester);

    expect(find.text(StringsAr.appName), findsWidgets);
    expect(find.text(StringsAr.appTagline), findsOneWidget);
    expect(find.text(StringsAr.navHome), findsOneWidget);
    expect(find.text(StringsAr.navDownloads), findsOneWidget);
    expect(find.text(StringsAr.navLibrary), findsOneWidget);
    expect(find.text(StringsAr.navSettings), findsOneWidget);
  });

  testWidgets('التنقل السفلي يبدّل الشاشات', (WidgetTester tester) async {
    final app = await runRealAsync(tester, buildTestApp);
    await tester.pumpWidget(app);
    await flushRealAsync(tester);

    await tester.tap(find.text(StringsAr.navDownloads));
    await tester.pump();
    expect(find.text(StringsAr.downloadsEmpty), findsOneWidget);

    await tester.tap(find.text(StringsAr.navSettings));
    await tester.pump();
    // شاشة الإعدادات تعرض مسار مجلد الحفظ الحقيقي (مجلد مؤقتات
    // النظام في الاختبارات — انظر buildTestApp).
    expect(find.text(Directory.systemTemp.path), findsOneWidget);

    await tester.tap(find.text(StringsAr.navLibrary));
    await tester.pump();
    expect(find.text(StringsAr.emptyLibrary), findsOneWidget);
  });
}
