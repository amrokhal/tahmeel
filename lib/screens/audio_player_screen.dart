import 'package:material_ui/material_ui.dart';

import '../l10n/strings_ar.dart';
import '../services/audio_player_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

const List<double> _speedOptions = <double>[0.5, 1.0, 1.5, 2.0];

/// شاشة تشغيل الصوت الكاملة: صورة/أيقونة كبيرة، العنوان، شريط تقدّم
/// مع الوقت الحالي والإجمالي، تشغيل/إيقاف، التالي/السابق داخل قائمة
/// المكتبة نفسها، وسرعات تشغيل.
///
/// تُبنى على `AudioPlayerService` المشتركة مع المشغّل المصغّر في
/// المكتبة — فالحالة واحدة في كل مكان.
class AudioPlayerScreen extends StatelessWidget {
  const AudioPlayerScreen({super.key, required this.service});

  final AudioPlayerService service;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(StringsAr.audioTab)),
      body: ListenableBuilder(
        listenable: service,
        builder: (context, _) {
          final current = service.current;
          if (current == null) {
            return const Center(
              child: Text(
                StringsAr.emptyLibrary,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            );
          }
          final durationMs = service.duration.inMilliseconds.toDouble();
          final positionMs = service.position.inMilliseconds
              .toDouble()
              .clamp(0.0, durationMs > 0 ? durationMs : 0.0)
              .toDouble();
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const SizedBox(height: 16),
                _buildArtwork(current.thumbnail),
                const SizedBox(height: 24),
                Text(
                  current.title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${current.platform} • ${current.qualityLabel}',
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 8),
                if (service.hasError && service.errorMessage != null)
                  Text(
                    service.errorMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.red),
                  ),
                const Spacer(),
                Row(
                  children: [
                    Text(
                      Formatters.formatDuration(
                        service.position.inSeconds.toDouble(),
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: durationMs > 0 ? positionMs : 0.0,
                        min: 0,
                        max: durationMs > 0 ? durationMs : 1.0,
                        onChanged: (value) =>
                            service.seekTo(Duration(milliseconds: value.round())),
                      ),
                    ),
                    Text(
                      Formatters.formatDuration(
                        service.duration.inSeconds.toDouble(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: StringsAr.previousTrack,
                      iconSize: 36,
                      icon: const Icon(Icons.skip_previous_rounded),
                      onPressed: service.hasPrevious ||
                              service.position > const Duration(seconds: 3)
                          ? () => service.previous()
                          : null,
                    ),
                    const SizedBox(width: 16),
                    IconButton(
                      tooltip: service.isPlaying
                          ? StringsAr.pause
                          : StringsAr.play,
                      iconSize: 72,
                      color: AppColors.deepSky,
                      icon: Icon(
                        service.isPlaying
                            ? Icons.pause_circle_filled_rounded
                            : Icons.play_circle_filled_rounded,
                      ),
                      onPressed: () => service.toggle(),
                    ),
                    const SizedBox(width: 16),
                    IconButton(
                      tooltip: StringsAr.nextTrack,
                      iconSize: 36,
                      icon: const Icon(Icons.skip_next_rounded),
                      onPressed: service.hasNext ? () => service.next() : null,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                PopupMenuButton<double>(
                  tooltip: StringsAr.playbackSpeed,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.speed_rounded),
                      const SizedBox(width: 4),
                      Text('${service.playbackSpeed}x'),
                    ],
                  ),
                  onSelected: (speed) => service.setSpeed(speed),
                  itemBuilder: (context) => _speedOptions
                      .map(
                        (speed) => PopupMenuItem<double>(
                          value: speed,
                          child: Text('${speed}x'),
                        ),
                      )
                      .toList(),
                ),
                const Spacer(),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildArtwork(String? thumbnail) {
    if (thumbnail != null && thumbnail.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Image.network(
          thumbnail,
          width: 180,
          height: 180,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _buildFallbackArtwork(),
        ),
      );
    }
    return _buildFallbackArtwork();
  }

  Widget _buildFallbackArtwork() {
    return Container(
      width: 180,
      height: 180,
      decoration: BoxDecoration(
        color: AppColors.babyBlue,
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Icon(
        Icons.audiotrack_rounded,
        size: 96,
        color: AppColors.deepSky,
      ),
    );
  }
}
