import 'package:connectivity_plus/connectivity_plus.dart';

/// مراقب اتصال الشبكة — تجريد حتى تُختبر إدارة التحميلات دون منصة
/// حقيقية (المرحلة 5: إيقاف التحميلات عند انقطاع الاتصال واستئنافها
/// عند عودته).
abstract class ConnectivityMonitor {
  /// بث يتغيّر عند تبدّل حالة الاتصال: true = متصل، false = غير متصل.
  Stream<bool> get onConnectivityChanged;

  /// حالة الاتصال الحالية.
  Future<bool> get isOnline;

  void dispose();
}

/// التنفيذ الحقيقي عبر connectivity_plus 7.x.
///
/// ملاحظة: `checkConnectivity` تعيد قائمة نتائج؛ أي نتيجة غير `none`
/// تعني وجود اتصال (واي فاي/بيانات/إيثرنت...). عند الشك (استثناء)
/// نعيد true حتى لا نحجب التحميلات بسبب خطأ استعلام.
class PluginConnectivityMonitor implements ConnectivityMonitor {
  PluginConnectivityMonitor({Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  @override
  Stream<bool> get onConnectivityChanged =>
      _connectivity.onConnectivityChanged.map(_hasConnection);

  @override
  Future<bool> get isOnline async {
    try {
      return _hasConnection(await _connectivity.checkConnectivity());
    } catch (_) {
      return true;
    }
  }

  static bool _hasConnection(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);

  @override
  void dispose() {}
}

/// تنفيذ يُقاد من بث خارجي — للاختبارات، وبديل احتياطي إن تعذّر
/// استخدام الإضافة (لا يعتمد على أي قناة منصة).
class StreamConnectivityMonitor implements ConnectivityMonitor {
  StreamConnectivityMonitor(this._stream, {this.initialOnline = true});

  final Stream<bool> _stream;
  final bool initialOnline;

  @override
  Stream<bool> get onConnectivityChanged => _stream;

  @override
  Future<bool> get isOnline async => initialOnline;

  @override
  void dispose() {}
}
