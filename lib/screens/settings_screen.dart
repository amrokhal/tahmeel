import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../db/app_database.dart';
import '../l10n/strings_ar.dart';
import '../services/download_manager.dart';
import '../services/ytdlp_service.dart';
import '../theme/app_theme.dart';

/// شاشة الإعدادات: مجلد الحفظ، الجودة الافتراضية، تحديث yt-dlp،
/// مسح السجل، حول التطبيق.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.database,
    required this.ytdlpService,
    required this.downloadManager,
  });

  final AppDatabase database;
  final YtdlpService ytdlpService;
  final DownloadManager downloadManager;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const String _qualityKey = 'default_quality';

  String _defaultQuality = 'best';
  int _maxConcurrent = DownloadManager.defaultMaxConcurrent;
  bool _updating = false;
  String? _updateMessage;

  @override
  void initState() {
    super.initState();
    _loadQuality();
    _maxConcurrent = widget.downloadManager.maxConcurrent;
  }

  Future<void> _loadQuality() async {
    final value = await widget.database.getSetting(_qualityKey);
    if (!mounted || value == null) return;
    setState(() => _defaultQuality = value);
  }

  Future<void> _setQuality(String? value) async {
    if (value == null) return;
    // القائمة تستجيب فورًا؛ الحفظ يتم في الخلفية دون حجبها.
    setState(() => _defaultQuality = value);
    unawaited(
      widget.database.setSetting(_qualityKey, value).catchError((_) {}),
    );
  }

  void _setMaxConcurrent(int? value) {
    if (value == null) return;
    setState(() => _maxConcurrent = value);
    unawaited(widget.downloadManager.setMaxConcurrent(value));
  }

  Future<void> _updateYtdlp() async {
    setState(() {
      _updating = true;
      _updateMessage = StringsAr.updateYtdlpChecking;
    });
    try {
      final updated = await widget.ytdlpService.updateYtdlp();
      if (!mounted) return;
      setState(() {
        _updateMessage = updated
            ? StringsAr.updateYtdlpDone
            : StringsAr.updateYtdlpAlreadyLatest;
      });
    } on YtdlpException {
      if (!mounted) return;
      setState(() => _updateMessage = StringsAr.updateYtdlpFailed);
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _clearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(StringsAr.clearHistory),
        content: const Text(StringsAr.clearHistoryConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(StringsAr.cancelAction),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(StringsAr.confirmDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // المسح يبدأ فورًا؛ التأكيد يظهر دون انتظار كتابة قاعدة البيانات.
    unawaited(widget.downloadManager.clearHistory());
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text(StringsAr.clearHistoryDone)));
  }

  /// يعيد الإعدادات إلى الافتراضية: الجودة 'best' والتزامن 3.
  Future<void> _resetSettings() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(StringsAr.resetSettings),
        content: const Text(StringsAr.resetSettingsConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(StringsAr.cancelAction),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(StringsAr.resetSettings),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.database.setSetting(_qualityKey, 'best');
    await widget.downloadManager.setMaxConcurrent(
      DownloadManager.defaultMaxConcurrent,
    );
    if (!mounted) return;
    setState(() {
      _defaultQuality = 'best';
      _maxConcurrent = DownloadManager.defaultMaxConcurrent;
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text(StringsAr.resetSettingsDone)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(StringsAr.settingsTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildSection(
            title: StringsAr.downloadFolder,
            child: ListTile(
              leading: const Icon(
                Icons.folder_rounded,
                color: AppColors.deepSky,
              ),
              title: const Text(StringsAr.downloadFolder),
              // المسار الحقيقي المُستخدم فعلًا (من المدير)، لا تسمية
              // ثابتة — كان سابقًا نصًا ثابتًا 'Downloads/Tahmeel'.
              subtitle: Text(widget.downloadManager.downloadsDir),
            ),
          ),
          const SizedBox(height: 16),
          _buildSection(
            title: StringsAr.defaultQuality,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.high_quality_rounded,
                    color: AppColors.deepSky,
                  ),
                  const SizedBox(width: 16),
                  const Expanded(child: Text(StringsAr.defaultQuality)),
                  DropdownButton<String>(
                    key: const ValueKey('default_quality_dropdown'),
                    value: _defaultQuality,
                    items: const [
                      DropdownMenuItem(
                        value: 'best',
                        child: Text(StringsAr.bestQuality),
                      ),
                      DropdownMenuItem(
                        value: '1080',
                        child: Text('1080p'),
                      ),
                      DropdownMenuItem(
                        value: '720',
                        child: Text('720p'),
                      ),
                      DropdownMenuItem(
                        value: '480',
                        child: Text('480p'),
                      ),
                      DropdownMenuItem(
                        value: '360',
                        child: Text('360p'),
                      ),
                      DropdownMenuItem(
                        value: 'audio',
                        child: Text(StringsAr.audioOnlyQuality),
                      ),
                    ],
                    onChanged: _setQuality,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _buildSection(
            title: StringsAr.maxConcurrentDownloads,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.layers_rounded,
                    color: AppColors.deepSky,
                  ),
                  const SizedBox(width: 16),
                  const Expanded(
                    child: Text(StringsAr.maxConcurrentDownloads),
                  ),
                  DropdownButton<int>(
                    key: const ValueKey('max_concurrent_dropdown'),
                    value: _maxConcurrent,
                    items: const [1, 2, 3, 5]
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text('$value'),
                          ),
                        )
                        .toList(),
                    onChanged: _setMaxConcurrent,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _buildSection(
            title: StringsAr.updateYtdlp,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ElevatedButton.icon(
                    onPressed: _updating ? null : _updateYtdlp,
                    icon: _updating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.system_update_rounded),
                    label: const Text(StringsAr.updateYtdlp),
                  ),
                  if (_updateMessage != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _updateMessage!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _buildSection(
            title: StringsAr.clearHistory,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: OutlinedButton.icon(
                onPressed: _clearHistory,
                icon: const Icon(Icons.delete_sweep_rounded),
                label: const Text(StringsAr.clearHistoryOnly),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _buildSection(
            title: StringsAr.resetSettings,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: OutlinedButton.icon(
                onPressed: _resetSettings,
                icon: const Icon(Icons.restart_alt_rounded),
                label: const Text(StringsAr.resetSettings),
              ),
            ),
          ),
          const SizedBox(height: 16),
          _buildSection(
            title: StringsAr.aboutApp,
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    StringsAr.appName,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.deepSky,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text('${StringsAr.versionLabel}: ${StringsAr.versionValue}'),
                  SizedBox(height: 8),
                  Text(
                    StringsAr.aboutText,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                  SizedBox(height: 8),
                  Text(
                    StringsAr.sourceCodeNote,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection({required String title, required Widget child}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: AppColors.deepSky,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          elevation: 0,
          color: AppColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.babyBlue),
          ),
          child: child,
        ),
      ],
    );
  }
}
