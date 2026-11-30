import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/download_item.dart';

/// طبقة قاعدة البيانات المحلية (sqflite).
///
/// جدولان:
/// - `downloads`: سجل كل التحميلات (نشطة ومكتملة وفاشلة) — مصدر شاشتي
///   التحميلات والمكتبة.
/// - `settings`: إعدادات مفتاح/قيمة (الجودة الافتراضية...).
///
/// يُمرَّر `factory` و`path` في الاختبارات فقط (قاعدة في الذاكرة عبر
/// sqflite_common_ffi)؛ في الإنتاج تُستخدم القيم الافتراضية.
class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;

  static const String _downloadsTable = 'downloads';
  static const String _settingsTable = 'settings';

  static Future<AppDatabase> open({DatabaseFactory? factory, String? path}) async {
    final dbFactory = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await getDatabasesPath(), 'tahmeel.db');
    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (Database db, int version) async {
          await db.execute('''
            CREATE TABLE $_downloadsTable(
              id TEXT PRIMARY KEY,
              url TEXT NOT NULL,
              title TEXT NOT NULL,
              platform TEXT NOT NULL DEFAULT '',
              media_type TEXT NOT NULL,
              format_id TEXT NOT NULL DEFAULT '',
              audio_format TEXT,
              quality_label TEXT NOT NULL DEFAULT '',
              output_path TEXT NOT NULL DEFAULT '',
              file_path TEXT,
              thumbnail TEXT,
              progress REAL NOT NULL DEFAULT 0,
              downloaded_bytes INTEGER,
              total_bytes INTEGER,
              status TEXT NOT NULL,
              error TEXT,
              file_size INTEGER,
              duration_seconds REAL,
              created_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE $_settingsTable(
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            )
          ''');
        },
        onUpgrade: (Database db, int oldVersion, int newVersion) async {
          // v1 → v2 (المرحلة 4): المسار النهائي الدقيق للملف + صيغة
          // استخراج الصوت. الأعمدة الجديدة nullable فلا حاجة لقيم افتراضية.
          if (oldVersion < 2) {
            await db.execute(
              'ALTER TABLE $_downloadsTable ADD COLUMN audio_format TEXT',
            );
            await db.execute(
              'ALTER TABLE $_downloadsTable ADD COLUMN file_path TEXT',
            );
          }
          // v2 → v3 (المرحلة 6): مدة الوسائط بالثواني لشارة المدة
          // على بطاقات المكتبة. العمود nullable فلا حاجة لقيمة افتراضية.
          if (oldVersion < 3) {
            await db.execute(
              'ALTER TABLE $_downloadsTable ADD COLUMN duration_seconds REAL',
            );
          }
        },
      ),
    );
    return AppDatabase._(db);
  }

  Future<void> close() => _db.close();

  // -- التحميلات -----------------------------------------------------------

  Future<void> insertDownload(DownloadItem item) async {
    await _db.insert(
      _downloadsTable,
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateDownload(DownloadItem item) async {
    await _db.update(
      _downloadsTable,
      item.toMap(),
      where: 'id = ?',
      whereArgs: <Object?>[item.id],
    );
  }

  Future<DownloadItem?> getDownload(String id) async {
    final rows = await _db.query(
      _downloadsTable,
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DownloadItem.fromMap(rows.first);
  }

  Future<List<DownloadItem>> getAllDownloads({DownloadStatus? status}) async {
    final rows = await _db.query(
      _downloadsTable,
      where: status == null ? null : 'status = ?',
      whereArgs: status == null ? null : <Object?>[status.value],
      orderBy: 'created_at DESC',
    );
    return rows.map(DownloadItem.fromMap).toList();
  }

  /// أحدث التحميلات المكتملة (قسم "أحدث التحميلات" في الرئيسية + المكتبة).
  Future<List<DownloadItem>> getRecentCompleted({int limit = 10}) async {
    final rows = await _db.query(
      _downloadsTable,
      where: 'status = ?',
      whereArgs: <Object?>[DownloadStatus.completed.value],
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(DownloadItem.fromMap).toList();
  }

  Future<void> deleteDownload(String id) async {
    await _db.delete(
      _downloadsTable,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<void> clearDownloads() async {
    await _db.delete(_downloadsTable);
  }

  // -- الإعدادات -----------------------------------------------------------

  Future<String?> getSetting(String key) async {
    final rows = await _db.query(
      _settingsTable,
      columns: <String>['value'],
      where: 'key = ?',
      whereArgs: <Object?>[key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) async {
    await _db.insert(
      _settingsTable,
      <String, Object?>{'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
