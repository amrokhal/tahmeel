import 'package:material_ui/material_ui.dart';

import 'db/app_database.dart';
import 'l10n/strings_ar.dart';
import 'screens/main_shell.dart';
import 'services/connectivity_monitor.dart';
import 'services/download_manager.dart';
import 'services/ytdlp_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = await AppDatabase.open();
  final ytdlpService = YtdlpService();
  final downloadManager = DownloadManager(
    ytdlpService: ytdlpService,
    database: database,
    // مراقبة الشبكة (المرحلة 5): إيقاف التحميلات عند انقطاع الاتصال
    // واستئنافها عند عودته — تُمرَّر هنا فقط (الاختبارات تمرّر وهميًا
    // أو لا تمرّر شيئًا).
    connectivityMonitor: PluginConnectivityMonitor(),
  );
  await downloadManager.init();
  runApp(
    TahmeelApp(
      database: database,
      ytdlpService: ytdlpService,
      downloadManager: downloadManager,
    ),
  );
}

/// جذر التطبيق — عربي RTL بالكامل، سمة بيبي بلو، خط Tajawal.
///
/// الاعتماديات تُمرَّر من `main()` (أو من الاختبارات بقيم وهمية/في
/// الذاكرة) — لا يُفتح أي مورد أصلي أثناء بناء الواجهة نفسها.
class TahmeelApp extends StatelessWidget {
  const TahmeelApp({
    super.key,
    required this.database,
    required this.ytdlpService,
    required this.downloadManager,
  });

  final AppDatabase database;
  final YtdlpService ytdlpService;
  final DownloadManager downloadManager;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: StringsAr.appName,
      theme: AppTheme.light(),
      // العربية أولًا واتجاه RTL إجباري.
      locale: const Locale('ar'),
      supportedLocales: const <Locale>[Locale('ar')],
      // ملاحظة Flutter 3.50: ترجمات Material/Cupertino العربية انتقلت إلى
      // حزمة material_ui — مندوبا flutter_localizations لا يدعمان 'ar' في
      // هذا الإصدار، لذلك تُستخدم قائمة مندوبي material_ui كاملة.
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: MainShell(
        database: database,
        ytdlpService: ytdlpService,
        downloadManager: downloadManager,
      ),
    );
  }
}
