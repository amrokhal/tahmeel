package com.tahmeel.downloader

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLException
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.Collections
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * الجسر بين Dart ومحرك yt-dlp المدمج (youtubedl-android 0.14.+).
 *
 * القنوات:
 * - MethodChannel `com.tahmeel.downloader/ytdlp`:
 *   `isInitialized`, `getInfo`, `startDownload`, `pauseDownload`,
 *   `cancelDownload`, `deletePartial`, `updateYtdlp`, `checkYtdlpUpdate`.
 * - EventChannel `com.tahmeel.downloader/ytdlp/progress`: أحداث التقدّم
 *   والإكمال/الفشل/الإلغاء/الإيقاف لكل عملية تحميل.
 *
 * كل العمليات الثقيلة تعمل في خيوط خلفية؛ `startDownload` تعيد معرّف
 * العملية فورًا، وتُرسَل النتيجة النهائية كحدث عبر EventChannel.
 *
 * عقود المرحلة 5:
 * - **الإيقاف المؤقت:** `pauseDownload` يقتل العملية ويُبقي الملف
 *   الجزئي `.part`؛ الاستئناف يعيد التشغيل مع `--continue` وقالب
 *   الإخراج نفسه (يضمنه الجسر دائمًا)، فيكمل yt-dlp من حيث توقف.
 * - **الإلغاء:** يقتل العملية ويحذف الملف الجزئي (انظر
 *   `deletePartialFiles`)؛ حدث `cancelled` يميّزه عن الفشل.
 * - **الخدمة الأمامية:** الجسر يملك دورة حياة
 *   `DownloadForegroundService`: يبدأها عند أول تحميل نشط، يحدّث
 *   إشعارها من تقدّم yt-dlp (بحد أقصى مرة/ثانية)، ويوقفها عند فراغ
 *   كل التحميلات. إيقاف الخدمة (زر الإشعار/موتها) يلغي التحميلات
 *   الجارية نظيفًا عبر `cancelAllActive`.
 *
 * ملاحظة مهمة: لم يُترجم هذا الكود محليًا (Gradle محظور على جهاز التطوير).
 * كُتب بعناية وفق توثيق youtubedl-android الرسمي، ويُتحقق منه عبر بناء
 * GitHub Actions + تجربة على جهاز حقيقي (المرحلة 10).
 */
class YtdlpBridge private constructor(
    private val context: Context,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL = "com.tahmeel.downloader/ytdlp"
        const val EVENT_CHANNEL = "com.tahmeel.downloader/ytdlp/progress"

        /** النسخة المسجّلة — تتيح للخدمة الأمامية إلغاء كل الجاري. */
        @Volatile
        private var instance: YtdlpBridge? = null

        fun registerWith(messenger: BinaryMessenger, context: Context) {
            val bridge = YtdlpBridge(context.applicationContext)
            MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler(bridge)
            EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(bridge)
            instance = bridge
            // لا تُهيَّأ المحرك هنا عمدًا (v1.0.1): التهيئة الثقيلة
            // (استخراج Python + yt-dlp + FFmpeg) كانت تعمل أثناء إقلاع
            // المحرك، واشتبه في أنها تُسقط التطبيق على بعض الأجهزة قبل
            // أول إطار. تُطلَب الآن صراحةً من Dart بعد أول إطار
            // (انظر `initialize`) فيبدأ التطبيق أولًا ثم تُهيَّأ في
            // الخلفية.
        }

        /** تلغي كل التحميلات الجارية (تستدعيها الخدمة عند إيقافها). */
        fun cancelAllActive() {
            instance?.cancelAllActiveInternal()
        }
    }

    private val executor = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var initialized = false

    @Volatile
    private var initError: String? = null

    /** بدأت التهيئة مرة واحدة على الأقل (حماية من التهيئة المكررة). */
    @Volatile
    private var initStarted = false

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    /** عمليات أُلغيت من Dart — تُترجم نتيجتها إلى "cancelled" لا "failed". */
    private val cancelledIds =
        Collections.synchronizedSet(mutableSetOf<String>())

    /** عمليات أُوقفت مؤقتًا — تُترجم نتيجتها إلى "paused" (الجزئي باقٍ). */
    private val pausedIds =
        Collections.synchronizedSet(mutableSetOf<String>())

    /** التحميلات الجارية حاليًا: processId ← العنوان (للإشعار). */
    private val activeDownloads = ConcurrentHashMap<String, String>()

    /** آخر نسبة تقدّم معروفة لكل عملية جارية. */
    private val downloadProgress = ConcurrentHashMap<String, Float>()

    /** وقت بدء كل عملية + مجلد إخراجها — لحذف الملفات الجزئية عند الإلغاء. */
    private val processStartTimes = ConcurrentHashMap<String, Long>()
    private val processOutputDirs = ConcurrentHashMap<String, String>()

    /** قفل يرتّب قرارات بدء/إيقاف الخدمة الأمامية (تجنّب سباق). */
    private val serviceLock = Any()

    @Volatile
    private var lastNotificationUpdate = 0L

    /**
     * تهيئة المحرك (استخراج ثنائيات Python + yt-dlp + FFmpeg) في خيط خلفي.
     * قد تستغرق ثوانٍ في أول تشغيل؛ Dart تستعلم عبر `isInitialized`.
     * تُستدعى مرة واحدة فقط (من `initialize`)؛ الاستدعاءات اللاحقة
     * لا تفعل شيئًا.
     */
    private fun initializeEngine() {
        if (initStarted) return
        initStarted = true
        executor.execute {
            try {
                YoutubeDL.getInstance().init(context)
                FFmpeg.getInstance().init(context)
                initialized = true
            } catch (e: YoutubeDLException) {
                initError = e.message
            } catch (e: Exception) {
                initError = e.message
            }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "initialize" -> {
                // بدء التهيئة (غير حاجبة) بعد أن يفتح التطبيق؛ النتيجة
                // تُستعلم عبر `isInitialized`.
                initializeEngine()
                result.success(null)
            }
            "isInitialized" -> result.success(initialized)
            "getInfo" -> handleGetInfo(call, result)
            "startDownload" -> handleStartDownload(call, result)
            "pauseDownload" -> handlePauseDownload(call, result)
            "cancelDownload" -> handleCancelDownload(call, result)
            "deletePartial" -> handleDeletePartial(call, result)
            "updateYtdlp" -> handleUpdateYtdlp(result)
            "checkYtdlpUpdate" -> handleCheckYtdlpUpdate(result)
            else -> result.notImplemented()
        }
    }

    /**
     * تحليل رابط: `yt-dlp --dump-json --skip-download`.
     * يعيد النص الخام كما يخرج من yt-dlp:
     * - سطر JSON واحد لفيديو/صورة منفردة.
     * - سطر JSON لكل مدخل في الألبوم/القائمة (يحوّلها Dart إلى entries).
     * لا يُستخدم `--flat-playlist` عمدًا: الألبومات تحتاج المعلومات الكاملة
     * لكل مدخل (روابط الصور المباشرة) لا الملخص.
     */
    private fun handleGetInfo(call: MethodCall, result: MethodChannel.Result) {
        val url = call.argument<String>("url")
        if (url.isNullOrBlank()) {
            result.error("INVALID_URL", "url is required", null)
            return
        }
        if (!initialized) {
            result.error(
                "ENGINE_NOT_READY",
                initError ?: "yt-dlp engine is not initialized yet",
                null,
            )
            return
        }
        executor.execute {
            try {
                val request = YoutubeDLRequest(url)
                request.addOption("--dump-json")
                request.addOption("--skip-download")
                request.addOption("--no-warnings")
                request.addOption("--ignore-errors")
                val response = YoutubeDL.getInstance().execute(
                    request,
                    "getinfo-${System.currentTimeMillis()}",
                    { _, _, _ -> },
                )
                val out = response.out?.trim().orEmpty()
                if (out.isEmpty()) {
                    result.error(
                        "NO_MEDIA",
                        response.err?.trim()?.takeIf { it.isNotEmpty() }
                            ?: "yt-dlp returned no media info",
                        null,
                    )
                } else {
                    result.success(out)
                }
            } catch (e: Exception) {
                result.error("GET_INFO_FAILED", e.message, null)
            }
        }
    }

    private fun handleStartDownload(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val url = call.argument<String>("url")
        val formatId = call.argument<String>("formatId")
        val audioFormat = call.argument<String>("audioFormat")
        val outputPath = call.argument<String>("outputPath")
        val title = call.argument<String>("title") ?: "تحميل"
        val resume = call.argument<Boolean>("resume") ?: false
        val processId = call.argument<String>("processId")
            ?: "dl-${System.currentTimeMillis()}"
        if (url.isNullOrBlank() || formatId.isNullOrBlank() ||
            outputPath.isNullOrBlank()
        ) {
            result.error(
                "INVALID_ARGS",
                "url, formatId and outputPath are required",
                null,
            )
            return
        }
        if (!initialized) {
            result.error(
                "ENGINE_NOT_READY",
                initError ?: "yt-dlp engine is not initialized yet",
                null,
            )
            return
        }
        executor.execute {
            try {
                val request = YoutubeDLRequest(url)
                if (formatId == "image") {
                    // رابط صورة مباشر — yt-dlp (المستخرج العام) ينزّل الملف كما هو.
                } else {
                    request.addOption("-f", formatId)
                    if (formatId.contains("+")) {
                        // فيديو + صوت منفصلان: الدمج عبر FFmpeg في حاوية mp4.
                        request.addOption("--merge-output-format", "mp4")
                    }
                    if (!audioFormat.isNullOrBlank()) {
                        // استخراج الصوت عبر FFmpeg (مثل MP3) من الصيغة الصوتية.
                        request.addOption("--extract-audio")
                        request.addOption("--audio-format", audioFormat)
                        request.addOption("--audio-quality", "0")
                    }
                }
                if (resume) {
                    // استئناف من الملف الجزئي `.part` بدل البدء من الصفر.
                    // قالب الإخراج نفسه دائمًا (يُبنى من outputPath هنا)،
                    // فيجد yt-dlp الجزئي ويكمله.
                    request.addOption("--continue")
                }
                request.addOption("-o", "$outputPath/%(title)s.%(ext)s")
                // طباعة المسار النهائي الدقيق للملف بعد اكتماله (وبعد
                // المعالجة اللاحقة مثل استخراج MP3) حتى يحفظه Dart في
                // السجل بدل تقدير `outputPath/title`.
                request.addOption("--print", "after_move:filepath")
                request.addOption("--print", "after_post_process:filepath")
                request.addOption("--no-warnings")
                request.addOption("--newline")
                request.addOption("--no-mtime")
                // سجلات حذف الجزئي عند الإلغاء: وقت البدء الأول (يُحفظ
                // عند الاستئناف حتى لا يفقد الجزئي القديم نطاقه).
                processStartTimes.putIfAbsent(
                    processId,
                    System.currentTimeMillis(),
                )
                processOutputDirs[processId] = outputPath
                noteDownloadStarted(processId, title)
                val response = YoutubeDL.getInstance().execute(
                    request,
                    processId,
                    { progress, eta, _ ->
                        downloadProgress[processId] = progress
                        noteDownloadProgress(processId, progress)
                        postEvent(
                            mapOf<String, Any>(
                                "processId" to processId,
                                "progress" to progress.toDouble(),
                                "etaInSeconds" to eta,
                                "status" to "progress",
                            ),
                        )
                    },
                )
                if (pausedIds.remove(processId)) {
                    // إيقاف مؤقت: الجزئي باقٍ عمدًا للاستئناف.
                    noteDownloadFinished(processId)
                    postEvent(
                        mapOf<String, Any>(
                            "processId" to processId,
                            "progress" to 0.0,
                            "status" to "paused",
                        ),
                    )
                } else if (cancelledIds.remove(processId)) {
                    noteDownloadFinished(processId)
                    cleanupPartialFiles(processId, response.out)
                    postEvent(
                        mapOf<String, Any>(
                            "processId" to processId,
                            "progress" to 0.0,
                            "status" to "cancelled",
                        ),
                    )
                } else if (response.exitCode == 0) {
                    noteDownloadFinished(processId)
                    clearPartialRecords(processId)
                    val completedEvent = mutableMapOf<String, Any>(
                        "processId" to processId,
                        "progress" to 100.0,
                        "status" to "completed",
                    )
                    // المسار النهائي: آخر سطر مسار مطلق في stdout
                    // (أسطر --print؛ أسطر التقدّم تبدأ بـ "[").
                    extractFinalFilePath(response.out)?.let { path ->
                        completedEvent["filePath"] = path
                    }
                    postEvent(completedEvent)
                } else {
                    noteDownloadFinished(processId)
                    postEvent(
                        mapOf<String, Any>(
                            "processId" to processId,
                            "progress" to 0.0,
                            "status" to "failed",
                            "error" to (
                                response.err?.trim()?.takeIf { it.isNotEmpty() }
                                    ?: "download failed (exit ${response.exitCode})"
                                ),
                        ),
                    )
                }
            } catch (e: Exception) {
                if (pausedIds.remove(processId)) {
                    noteDownloadFinished(processId)
                    postEvent(
                        mapOf<String, Any>(
                            "processId" to processId,
                            "progress" to 0.0,
                            "status" to "paused",
                        ),
                    )
                } else if (cancelledIds.remove(processId)) {
                    noteDownloadFinished(processId)
                    cleanupPartialFiles(processId, null)
                    postEvent(
                        mapOf<String, Any>(
                            "processId" to processId,
                            "progress" to 0.0,
                            "status" to "cancelled",
                        ),
                    )
                } else {
                    noteDownloadFinished(processId)
                    postEvent(
                        mapOf<String, Any>(
                            "processId" to processId,
                            "progress" to 0.0,
                            "status" to "failed",
                            "error" to (e.message ?: "download failed"),
                        ),
                    )
                }
            }
        }
        // يعيد المعرف فورًا؛ النتيجة النهائية تصل كحدث عبر EventChannel.
        result.success(processId)
    }

    /**
     * إيقاف مؤقت: يقتل العملية دون حذف الجزئي (الاستئناف يكمله).
     * حدث `paused` يصل عبر EventChannel (لا عبر result هنا).
     */
    private fun handlePauseDownload(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val processId = call.argument<String>("processId")
        if (processId.isNullOrBlank()) {
            result.error("INVALID_ARGS", "processId is required", null)
            return
        }
        pausedIds.add(processId)
        try {
            YoutubeDL.getInstance().destroyProcessById(processId)
        } catch (e: Exception) {
            // العملية ربما انتهت بالفعل؛ الإيقاف يُعتبر ناجحًا.
        }
        result.success(null)
    }

    private fun handleCancelDownload(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val processId = call.argument<String>("processId")
        if (processId.isNullOrBlank()) {
            result.error("INVALID_ARGS", "processId is required", null)
            return
        }
        cancelledIds.add(processId)
        try {
            YoutubeDL.getInstance().destroyProcessById(processId)
        } catch (e: Exception) {
            // العملية ربما انتهت بالفعل؛ الإلغاء يُعتبر ناجحًا.
        }
        // تنظيف الجزئي يتم في خيط التنفيذ عند وصول نتيجة العملية
        // (cleanupPartialFiles) — أما إن كانت العملية منتهية أصلًا
        // (لا خيط تنفيذ حي)، فنظّف هنا مباشرة.
        executor.execute {
            Thread.sleep(500)
            if (!activeDownloads.containsKey(processId)) {
                cleanupPartialFiles(processId, null)
            }
        }
        result.success(null)
    }

    /**
     * حذف الملف الجزئي لعنصر متوقف/فاشل بلا عملية جارية (إلغاء من
     * الواجهة). لا يحذف أي ملف مكتمل.
     */
    private fun handleDeletePartial(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val processId = call.argument<String>("processId")
        if (processId.isNullOrBlank()) {
            result.error("INVALID_ARGS", "processId is required", null)
            return
        }
        executor.execute {
            cleanupPartialFiles(processId, null)
            result.success(null)
        }
    }

    private fun handleUpdateYtdlp(result: MethodChannel.Result) {
        executor.execute {
            try {
                // updateYoutubeDL يعيد enum (DONE / ALREADY_UP_TO_DATE)،
                // وقناة Dart تتوقع bool — والـ codec لا يسلّم enum أصلًا،
                // فيجب التحويل هنا: true فقط عند تحديث فعلي.
                val updated = YoutubeDL.getInstance().updateYoutubeDL(context)
                result.success(updated == YoutubeDL.UpdateStatus.DONE)
            } catch (e: Exception) {
                result.error("UPDATE_FAILED", e.message, null)
            }
        }
    }

    /**
     * فحص توفر تحديث لـ yt-dlp **دون تنزيل أي شيء** (المرحلة 7).
     *
     * يقارن نسخة yt-dlp المدمجة مع أحدث إصدار على GitHub. يعيد true
     * فقط عند توفر إصدار أحدث؛ أي خطأ (بلا إنترنت، تعذّر GitHub، تعذّر
     * قراءة النسخة) يعيد false بصمت — الفحص تذكير لطيف لا يجوز أن
     * يفشل بصوت عالٍ.
     *
     * تحذير: `YoutubeDL.version(context)` واجهة موثقة في
     * youtubedl-android (يستخدمها YTDLnis لعرض النسخة)، لكن هذا
     * الكود لم يُترجم محليًا إطلاقًا (Gradle محظور) — أول ترجمة في
     * بناء GitHub Actions (المرحلة 10). إن لم توجد الدالة في 0.14،
     * البديل تنفيذ `yt-dlp --version` عبر `YoutubeDLRequest` مع
     * خيار `--version` وقراءة `response.out`.
     */
    private fun handleCheckYtdlpUpdate(result: MethodChannel.Result) {
        executor.execute {
            try {
                result.success(isYtdlpUpdateAvailable())
            } catch (e: Exception) {
                result.success(false)
            }
        }
    }

    private fun isYtdlpUpdateAvailable(): Boolean {
        val current = try {
            YoutubeDL.getInstance().version(context)?.trim()
        } catch (e: Exception) {
            null
        }
        if (current.isNullOrBlank()) return false
        val latest = fetchLatestYtdlpVersion() ?: return false
        return compareVersions(latest, current) > 0
    }

    /** أحدث إصدار yt-dlp من GitHub API (بلا مصادقة، مهل قصيرة). */
    private fun fetchLatestYtdlpVersion(): String? {
        var connection: HttpURLConnection? = null
        try {
            val url = URL(
                "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest",
            )
            connection = url.openConnection() as HttpURLConnection
            connection.connectTimeout = 5000
            connection.readTimeout = 5000
            connection.setRequestProperty(
                "Accept",
                "application/vnd.github+json",
            )
            if (connection.responseCode != HttpURLConnection.HTTP_OK) {
                return null
            }
            val body = connection.inputStream.bufferedReader().use {
                it.readText()
            }
            val match = Regex("\"tag_name\"\\s*:\\s*\"([^\"]+)\"").find(body)
                ?: return null
            return match.groupValues[1].trim().removePrefix("v")
        } catch (e: Exception) {
            return null
        } finally {
            connection?.disconnect()
        }
    }

    /** مقارنة إصدارين عدديًا (2025.10.14 > 2025.10.07). */
    private fun compareVersions(a: String, b: String): Int {
        val aParts = a.split(".", "-").mapNotNull { it.toIntOrNull() }
        val bParts = b.split(".", "-").mapNotNull { it.toIntOrNull() }
        val length = maxOf(aParts.size, bParts.size)
        for (i in 0 until length) {
            val av = aParts.getOrElse(i) { 0 }
            val bv = bParts.getOrElse(i) { 0 }
            if (av != bv) return av.compareTo(bv)
        }
        return 0
    }

    /**
     * يستخرج المسار النهائي للملف من stdout بعد اكتمال التحميل.
     *
     * أسطر `--print after_move:filepath` / `after_post_process:filepath`
     * هي مسارات مطلقة bare، بينما أسطر التقدّم تبدأ بـ `[download]`
     * وأسطر السجلات تبدأ بـ `[`. آخر سطر مسار مطلق هو الملف النهائي
     * (بعد الدمج/الاستخراج والنقل) — إن وجد.
     */
    private fun extractFinalFilePath(output: String?): String? {
        if (output.isNullOrBlank()) return null
        return output
            .lines()
            .map { it.trim() }
            .filter { it.isNotEmpty() && !it.startsWith("[") && it.startsWith("/") }
            .lastOrNull()
    }

    /**
     * يستخرج مسارات الوجهة من stdout: أسطر
     * `[download] Destination: /path/to/file` — الملف الجزئي المقابل
     * هو `<path>.part` (ومشتقات الأجزاء `<path>.part-Frag*`).
     */
    private fun parseDestinationPaths(output: String?): List<String> {
        if (output.isNullOrBlank()) return emptyList()
        val prefix = "[download] Destination: "
        return output
            .lines()
            .map { it.trim() }
            .filter { it.startsWith(prefix) }
            .map { it.substring(prefix.length).trim() }
            .filter { it.startsWith("/") }
    }

    /**
     * يحذف الملفات الجزئية لعملية (أفضل جهد — لا يرمي أبدًا).
     *
     * الآلية الحتمية أولًا: أسطر الوجهة من stdout (إن توفرت) تعطي
     * المسار الدقيق — يُحذف `<dest>.part` ومشتقات `<dest>.part-Frag*`.
     * الاحتياطي (بلا stdout): مسح مجلد الإخراج للملفات الجزئية
     * المعدّلة بعد بدء العملية — **فقط إن لم يكن أي تحميل آخر جاريًا**
     * حينها، حتى لا يُحذف جزئي تحميل متزامن آخر خطأً. الملفات
     * اليتيمة المتبقية غير ضارة (يستأنفها تحميل لاحق لنفس العنوان
     * أو تبقى حتى يُعاد تحميله).
     *
     * لا يُحذف أبدًا ملف بلا لاحقة جزئية (قد يكون ملفًا مكتملًا سابقًا
     * بنفس الاسم — مثلًا وسيط فيديو غير مدمج).
     */
    private fun cleanupPartialFiles(processId: String, stdout: String?) {
        try {
            val dirPath = processOutputDirs[processId] ?: return
            val dir = File(dirPath)
            if (!dir.isDirectory) {
                clearPartialRecords(processId)
                return
            }
            val destinations = parseDestinationPaths(stdout)
            if (destinations.isNotEmpty()) {
                for (dest in destinations) {
                    File("$dest.part").delete()
                    val baseName = File(dest).name
                    dir.listFiles()?.forEach { file ->
                        if (file.name.startsWith("$baseName.part-Frag")) {
                            file.delete()
                        }
                    }
                }
                clearPartialRecords(processId)
            } else if (activeDownloads.isEmpty()) {
                val startTime = processStartTimes[processId] ?: return
                dir.listFiles()?.forEach { file ->
                    val name = file.name
                    val isPartial = name.endsWith(".part") ||
                        name.contains(".part-Frag") ||
                        name.endsWith(".ytdl") ||
                        name.endsWith(".tmp")
                    if (isPartial && file.lastModified() >= startTime) {
                        file.delete()
                    }
                }
                clearPartialRecords(processId)
            }
            // تحميلات أخرى جارية ولا وجهات معروفة: لا نحذف شيئًا ولا
            // نمسح السجلات — تنظيف لاحق (deletePartial) يعيد المحاولة.
        } catch (_: Exception) {
            // الحذف أفضل جهد — السجلات تبقى لمحاولة تنظيف لاحقة.
        }
    }

    private fun clearPartialRecords(processId: String) {
        processStartTimes.remove(processId)
        processOutputDirs.remove(processId)
    }

    /** يلغي كل التحميلات الجارية (من الخدمة الأمامية). */
    private fun cancelAllActiveInternal() {
        val ids = activeDownloads.keys.toList()
        for (id in ids) {
            cancelledIds.add(id)
            try {
                YoutubeDL.getInstance().destroyProcessById(id)
            } catch (_: Exception) {
                // العملية ربما انتهت؛ نكمل مع الباقي.
            }
        }
    }

    // -- دورة حياة الخدمة الأمامية ---------------------------------------

    private fun noteDownloadStarted(processId: String, title: String) {
        val wasEmpty = synchronized(serviceLock) {
            val empty = activeDownloads.isEmpty()
            activeDownloads[processId] = title
            downloadProgress[processId] = 0f
            empty
        }
        if (wasEmpty) {
            DownloadForegroundService.start(context, title, 0f)
        }
    }

    private fun noteDownloadProgress(processId: String, progress: Float) {
        val now = System.currentTimeMillis()
        if (now - lastNotificationUpdate < 1000) return
        lastNotificationUpdate = now
        val title = activeDownloads[processId] ?: return
        DownloadForegroundService.update(
            context,
            title,
            progress,
            activeDownloads.size,
        )
    }

    private fun noteDownloadFinished(processId: String) {
        val becameEmpty = synchronized(serviceLock) {
            activeDownloads.remove(processId)
            downloadProgress.remove(processId)
            activeDownloads.isEmpty()
        }
        if (becameEmpty) {
            DownloadForegroundService.stop(context)
        }
    }

    private fun postEvent(event: Map<String, Any>) {
        mainHandler.post { eventSink?.success(event) }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }
}
