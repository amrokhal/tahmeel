import 'package:material_ui/material_ui.dart';

/// هوية التطبيق البصرية — ألوان هادئة جدًا وبسيطة: سماوي فاتح (بيبي بلو).
///
/// قرار منذر (المرحلة 1، §8): الألوان هادئة شديد وبسيطة، سماوي فاتح بيبي بلو.
/// يُستخدم هذا الملف في كل الشاشات؛ لا تُكتب ألوان مبعثرة في الواجهات.
class AppColors {
  AppColors._();

  /// السماوي الفاتح الأساسي (بيبي بلو).
  static const Color babyBlue = Color(0xFFAEDFF7);

  /// سماوي أغمق قليلًا للعناصر التفاعلية والنصوص على الخلفيات الفاتحة.
  static const Color babyBlueDark = Color(0xFF5FA8C9);

  /// أزرق هادئ للنصوص والعناوين.
  static const Color deepSky = Color(0xFF2F6690);

  /// خلفية التطبيق — أبيض مائل إلى السماوي.
  static const Color background = Color(0xFFF4FAFE);

  /// خلفية البطاقات.
  static const Color card = Color(0xFFFFFFFF);

  /// نص أساسي داكن هادئ.
  static const Color textPrimary = Color(0xFF1F2937);

  /// نص ثانوي رمادي مزرق.
  static const Color textSecondary = Color(0xFF64748B);

  /// لون نجاح هادئ.
  static const Color success = Color(0xFF4C9A7A);

  /// لون خطأ هادئ.
  static const Color error = Color(0xFFC96A6A);
}

/// سمة التطبيق الكاملة: عربي RTL + خط Tajawal على كل شيء بما فيه الأزرار.
///
/// درس DAYN: الأزرار ظهرت في البداية كمربعات فارغة لأن الخط العربي لم يُضبط
/// على أنماط الأزرار — لذلك يُضبط الخط هنا على مستوى السمة كاملًا.
class AppTheme {
  AppTheme._();

  static ThemeData light() {
    const tajawal = TextStyle(fontFamily: 'Tajawal');
    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.babyBlue,
        primary: AppColors.babyBlueDark,
        onPrimary: Colors.white,
        surface: AppColors.card,
      ),
      scaffoldBackgroundColor: AppColors.background,
      // لا يوجد fontFamily في ThemeData.copyWith — الخط يُضبط عبر textTheme
      // أدناه وعلى أنماط الأزرار والإدخال صراحةً.
      textTheme: base.textTheme.apply(fontFamily: 'Tajawal'),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.babyBlue,
        foregroundColor: AppColors.textPrimary,
        titleTextStyle: TextStyle(
          fontFamily: 'Tajawal',
          fontWeight: FontWeight.bold,
          fontSize: 20,
          color: AppColors.textPrimary,
        ),
      ),
      // الخط على الأزرار — إلزامي (درس DAYN).
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          textStyle: tajawal.copyWith(
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          textStyle: tajawal.copyWith(fontWeight: FontWeight.bold),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          textStyle: tajawal.copyWith(fontWeight: FontWeight.bold),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        hintStyle: TextStyle(fontFamily: 'Tajawal'),
        labelStyle: TextStyle(fontFamily: 'Tajawal'),
      ),
    );
  }
}
