import 'package:downloader/db/app_database.dart';
import 'package:downloader/models/download_item.dart';

/// قاعدة بيانات وهمية للاختبارات: تحفظ السجلات في الذاكرة فقط.
class FakeAppDatabase implements AppDatabase {
  final Map<String, DownloadItem> _items = <String, DownloadItem>{};
  final Map<String, String> _settings = <String, String>{};

  /// عدّادات استدعاء (لاختبارات الأداء في المرحلة 9): كم مرة كُتب
  /// تقدّم في القاعدة، وكم مرة قُرئت "أحدث التحميلات".
  int updateDownloadCallCount = 0;
  int getRecentCompletedCallCount = 0;

  @override
  Future<void> close() async {}

  @override
  Future<void> insertDownload(DownloadItem item) async {
    _items[item.id] = item;
  }

  @override
  Future<void> updateDownload(DownloadItem item) async {
    updateDownloadCallCount++;
    _items[item.id] = item;
  }

  @override
  Future<DownloadItem?> getDownload(String id) async => _items[id];

  @override
  Future<List<DownloadItem>> getAllDownloads({DownloadStatus? status}) async {
    final items = _items.values
        .where((item) => status == null || item.status == status)
        .toList(growable: false);
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  @override
  Future<List<DownloadItem>> getRecentCompleted({int limit = 10}) async {
    getRecentCompletedCallCount++;
    final completed = _items.values
        .where((item) => item.status == DownloadStatus.completed)
        .toList(growable: false);
    completed.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return completed.take(limit).toList(growable: false);
  }

  @override
  Future<void> deleteDownload(String id) async {
    _items.remove(id);
  }

  @override
  Future<void> clearDownloads() async {
    _items.clear();
  }

  @override
  Future<String?> getSetting(String key) async => _settings[key];

  @override
  Future<void> setSetting(String key, String value) async {
    _settings[key] = value;
  }
}
