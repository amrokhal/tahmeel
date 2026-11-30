import 'package:material_ui/material_ui.dart';

import '../l10n/strings_ar.dart';
import '../models/download_item.dart';
import '../services/download_manager.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

/// شاشة التحميلات: قائمة التحميلات مع النسبة والسرعة والوقت المتبقي،
/// وأزرار إيقاف مؤقت/استئناف/إلغاء/إعادة محاولة.
///
/// تُقاد من `DownloadManager` (ChangeNotifier)؛ التنفيذ الخلفي الحقيقي
/// (Foreground Service) يأتي في المرحلة 5.
class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key, required this.downloadManager});

  final DownloadManager downloadManager;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(StringsAr.downloadsTitle)),
      body: ListenableBuilder(
        listenable: downloadManager,
        builder: (context, _) {
          final items = downloadManager.items;
          if (items.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.download_rounded,
                    size: 64,
                    color: AppColors.babyBlueDark,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    StringsAr.downloadsEmpty,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ],
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            itemBuilder: (context, index) =>
                _DownloadCard(item: items[index], manager: downloadManager),
          );
        },
      ),
    );
  }
}

class _DownloadCard extends StatelessWidget {
  const _DownloadCard({required this.item, required this.manager});

  final DownloadItem item;
  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: AppColors.card,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.babyBlue),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _buildTypeIcon(item.mediaType),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                _buildStatusChip(item.status),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${item.platform} • ${item.qualityLabel}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: item.status == DownloadStatus.completed
                  ? 1
                  : (item.progress / 100).clamp(0, 1),
              backgroundColor: AppColors.babyBlue,
              color: _progressColor(item.status),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  Formatters.formatPercent(item.progress),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(width: 12),
                if (item.speedBytesPerSec != null &&
                    item.status == DownloadStatus.downloading)
                  Text(
                    '${StringsAr.downloadSpeed}: ${Formatters.formatSpeed(item.speedBytesPerSec)}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                if (item.etaInSeconds != null &&
                    item.status == DownloadStatus.downloading)
                  Text(
                    ' • ${StringsAr.remainingTime}: ${Formatters.formatEta(item.etaInSeconds)}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                if ((item.status == DownloadStatus.failed ||
                        item.status == DownloadStatus.retrying) &&
                    item.error != null)
                  Expanded(
                    child: Text(
                      item.error!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.error,
                      ),
                    ),
                  ),
              ],
            ),
            if (item.status == DownloadStatus.retrying) ...[
              const SizedBox(height: 4),
              Text(
                '${StringsAr.autoRetryScheduled} • ${StringsAr.retryAttempt(manager.retryCountFor(item.id), manager.retryBackoffs.length)}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            if (item.status == DownloadStatus.failed &&
                manager.retryCountFor(item.id) > 0) ...[
              const SizedBox(height: 4),
              Text(
                StringsAr.retryAttempt(
                  manager.retryCountFor(item.id),
                  manager.retryBackoffs.length,
                ),
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 4),
            _buildActions(context),
          ],
        ),
      ),
    );
  }

  Color _progressColor(DownloadStatus status) {
    return switch (status) {
      DownloadStatus.completed => AppColors.success,
      DownloadStatus.failed => AppColors.error,
      _ => AppColors.babyBlueDark,
    };
  }

  Widget _buildStatusChip(DownloadStatus status) {
    final label = switch (status) {
      DownloadStatus.queued => StringsAr.queued,
      DownloadStatus.downloading => StringsAr.downloading,
      DownloadStatus.paused => StringsAr.paused,
      DownloadStatus.completed => StringsAr.completed,
      DownloadStatus.failed => StringsAr.failed,
      DownloadStatus.cancelled => StringsAr.cancelled,
      DownloadStatus.retrying => StringsAr.retrying,
    };
    final color = switch (status) {
      DownloadStatus.completed => AppColors.success,
      DownloadStatus.failed => AppColors.error,
      _ => AppColors.babyBlueDark,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.babyBlue,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, color: color),
      ),
    );
  }

  Widget _buildTypeIcon(MediaType type) {
    final icon = switch (type) {
      MediaType.video => Icons.play_circle_filled_rounded,
      MediaType.audio => Icons.audiotrack_rounded,
      MediaType.image => Icons.image_rounded,
    };
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: AppColors.babyBlue,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: AppColors.deepSky),
    );
  }

  Widget _buildActions(BuildContext context) {
    final buttons = <Widget>[];
    switch (item.status) {
      case DownloadStatus.downloading:
      case DownloadStatus.queued:
        buttons.add(
          _actionButton(
            icon: Icons.pause_rounded,
            label: StringsAr.pause,
            onPressed: () => manager.pauseDownload(item.id),
          ),
        );
        buttons.add(
          _actionButton(
            icon: Icons.close_rounded,
            label: StringsAr.cancel,
            onPressed: () => manager.cancelDownload(item.id),
          ),
        );
      case DownloadStatus.paused:
        buttons.add(
          _actionButton(
            icon: Icons.play_arrow_rounded,
            label: StringsAr.resume,
            onPressed: () => manager.resumeDownload(item.id),
          ),
        );
        buttons.add(
          _actionButton(
            icon: Icons.close_rounded,
            label: StringsAr.cancel,
            onPressed: () => manager.cancelDownload(item.id),
          ),
        );
      case DownloadStatus.failed:
        buttons.add(
          _actionButton(
            icon: Icons.refresh_rounded,
            label: StringsAr.retry,
            onPressed: () => manager.retryDownload(item.id),
          ),
        );
        buttons.add(
          _actionButton(
            icon: Icons.delete_outline_rounded,
            label: StringsAr.remove,
            onPressed: () => manager.removeDownload(item.id),
          ),
        );
      case DownloadStatus.retrying:
        buttons.add(
          _actionButton(
            icon: Icons.refresh_rounded,
            label: StringsAr.retry,
            onPressed: () => manager.retryDownload(item.id),
          ),
        );
        buttons.add(
          _actionButton(
            icon: Icons.close_rounded,
            label: StringsAr.cancel,
            onPressed: () => manager.cancelDownload(item.id),
          ),
        );
      case DownloadStatus.cancelled:
        buttons.add(
          _actionButton(
            icon: Icons.delete_outline_rounded,
            label: StringsAr.remove,
            onPressed: () => manager.removeDownload(item.id),
          ),
        );
      case DownloadStatus.completed:
        buttons.add(
          _actionButton(
            icon: Icons.delete_outline_rounded,
            label: StringsAr.remove,
            onPressed: () => manager.removeDownload(item.id),
          ),
        );
    }
    return Wrap(spacing: 8, children: buttons);
  }

  Widget _actionButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}
