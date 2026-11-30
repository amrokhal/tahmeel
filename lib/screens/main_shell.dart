import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../db/app_database.dart';
import '../l10n/strings_ar.dart';
import '../services/download_manager.dart';
import '../services/ytdlp_service.dart';
import '../services/ytdlp_update_checker.dart';
import 'downloads_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'settings_screen.dart';

/// الهيكل الرئيسي: شريط تنقل سفلي بأربع شاشات (الرئيسية / التحميلات /
/// المكتبة / الإعدادات). شاشة التحليل تُدفع فوق الهيكل عبر Navigator
/// من الرئيسية (فلا تُخفي شريط التنقل إلا أثناء التحليل — سلوك معتاد).
class MainShell extends StatefulWidget {
  const MainShell({
    super.key,
    required this.database,
    required this.ytdlpService,
    required this.downloadManager,
  });

  final AppDatabase database;
  final YtdlpService ytdlpService;
  final DownloadManager downloadManager;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  late final YtdlpUpdateChecker _updateChecker = YtdlpUpdateChecker(
    database: widget.database,
    ytdlpService: widget.ytdlpService,
  );

  @override
  void initState() {
    super.initState();
    // فحص تحديث yt-dlp عند البدء (المرحلة 7): مرة كل 24 ساعة كحد
    // أقصى، غير حاجب، وتذكير لطيف فقط عند توفر تحديث فعلًا.
    // تهيئة المحرك (v1.0.1): تُطلَب بعد أول إطار حتى يفتح التطبيق
    // أولًا، بدل التهيئة أثناء الإقلاع التي كانت تُسقطه على بعض
    // الأجهزة قبل ظهور الواجهة.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) {
        unawaited(widget.ytdlpService.initialize());
        _maybePromptYtdlpUpdate();
      },
    );
  }

  void _goToDownloads() => setState(() => _index = 1);

  Future<void> _maybePromptYtdlpUpdate() async {
    bool available;
    try {
      available = await _updateChecker.maybeCheckForUpdate();
    } catch (_) {
      return;
    }
    if (!available || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(StringsAr.ytdlpUpdateAvailable),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: StringsAr.updateNow,
          onPressed: _updateYtdlpNow,
        ),
      ),
    );
  }

  Future<void> _updateYtdlpNow() async {
    try {
      final updated = await widget.ytdlpService.updateYtdlp();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            updated
                ? StringsAr.updateYtdlpDone
                : StringsAr.updateYtdlpAlreadyLatest,
          ),
        ),
      );
    } on YtdlpException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(StringsAr.updateYtdlpFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          HomeScreen(
            downloadManager: widget.downloadManager,
            database: widget.database,
            ytdlpService: widget.ytdlpService,
            onGoToDownloads: _goToDownloads,
          ),
          DownloadsScreen(downloadManager: widget.downloadManager),
          LibraryScreen(
            database: widget.database,
            downloadManager: widget.downloadManager,
          ),
          SettingsScreen(
            database: widget.database,
            ytdlpService: widget.ytdlpService,
            downloadManager: widget.downloadManager,
          ),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _index,
        onTap: (index) => setState(() => _index = index),
        type: BottomNavigationBarType.fixed,
        selectedItemColor: Theme.of(context).colorScheme.primary,
        unselectedItemColor: Colors.grey,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_rounded),
            label: StringsAr.navHome,
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.download_rounded),
            label: StringsAr.navDownloads,
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.video_library_rounded),
            label: StringsAr.navLibrary,
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.settings_rounded),
            label: StringsAr.navSettings,
          ),
        ],
      ),
    );
  }
}
