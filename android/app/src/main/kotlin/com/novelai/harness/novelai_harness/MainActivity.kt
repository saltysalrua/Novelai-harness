package com.novelai.harness.novelai_harness

import android.Manifest
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Proxy
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import android.util.TypedValue
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

// / 图片成品写入系统媒体库 (MediaStore)、自选 SAF 目录与剪贴板的原生通道。
// /
// / 作用域存储 (Android 10+) 下应用私有目录对其他应用不可见；
// / 经 MediaStore 写入公共 Pictures 目录的图片会被媒体库原生登记，
// / 相册与文件管理器立即可见，无需任何存储权限 (Q+)。
// /
// / 自选导出目录：ACTION_OPEN_DOCUMENT_TREE 由用户亲自挑选任意文件夹，
// / 授权持久化 (takePersistableUriPermission) 后重启仍生效；成品经
// / DocumentsContract 写入该目录树，自动创建命名模板子目录且不覆盖同名文件。
// /
// / 安卓系统剪贴板不支持裸位图字节，只能携带 content:// URI；
// / 复制图像先把字节写入应用缓存目录，经 FileProvider 暴露为 URI
// / 再放入剪贴板 (ClipData.newUri)，聊天/编辑类应用可直接粘贴。
class MainActivity : FlutterActivity() {
    private val channelName = "novelai_harness/media_store"
    private val systemAccentChannelName = "novelai_harness/system_accent"
    private val systemProxyChannelName = "novelai_harness/system_proxy"
    private val clipboardDirName = "clipboard"
    private var prootSandboxManager: ProotSandboxManager? = null
    private var systemProxyChannel: MethodChannel? = null
    private var proxyChangeReceiver: BroadcastReceiver? = null

    private fun getOrCreateProotSandboxManager(): ProotSandboxManager =
        prootSandboxManager ?: ProotSandboxManager(applicationContext).also {
            prootSandboxManager = it
        }

    // / SAF 目录选择结果回调 (pickDirectory 挂起等待本次选择)
    private var pendingPickResult: MethodChannel.Result? = null

    // / 运行时存储/媒体权限请求结果回调
    private var pendingPermissionResult: MethodChannel.Result? = null

    // / SAF 目录选择请求码 (onActivityResult 分流用；FlutterActivity 直接
    // / 继承 android.app.Activity 而非 ComponentActivity，没有 ActivityResult API)
    private val pickDirectoryRequestCode = 0x4E41

    // / 运行时存储/媒体权限请求码
    private val storagePermissionRequestCode = 0x4E42

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveImage" -> handleSaveImage(call, result)
                    "saveMediaFile" -> handleSaveMediaFile(call, result)
                    "copyImage" -> handleCopyImage(call, result)
                    "pickDirectory" -> handlePickDirectory(result)
                    "getTreeInfo" -> handleTreeInfo(call, result)
                    "saveImageToTree" -> handleSaveImageToTree(call, result)
                    "saveFileToTree" -> handleSaveFileToTree(call, result)
                    "openVideoPlayer" -> handleOpenVideoPlayer(call, result)
                    "openFileExternal" -> handleOpenFileExternal(call, result)
                    "hasStoragePermission" -> result.success(hasStoragePermissions())
                    "requestStoragePermission" -> handleRequestStoragePermission(result)
                    "openAppSettings" -> handleOpenAppSettings(result)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, systemAccentChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAccentColor" -> result.success(readSystemAccentColorArgb())
                    else -> result.notImplemented()
                }
            }
        val proxyChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, systemProxyChannelName)
        proxyChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getSystemProxy" -> result.success(readSystemProxyMap())
                else -> result.notImplemented()
            }
        }
        systemProxyChannel = proxyChannel
        registerProxyChangeReceiver()
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            ProotSandboxManager.CHANNEL_NAME,
        ).setMethodCallHandler { call, result ->
            getOrCreateProotSandboxManager().handleMethodCall(call, result)
        }
    }

    override fun onDestroy() {
        unregisterProxyChangeReceiver()
        systemProxyChannel = null
        prootSandboxManager?.shutdown()
        prootSandboxManager = null
        super.onDestroy()
    }

    private fun registerProxyChangeReceiver() {
        unregisterProxyChangeReceiver()
        val receiver =
            object : BroadcastReceiver() {
                override fun onReceive(context: Context?, intent: Intent?) {
                    systemProxyChannel?.invokeMethod("onSystemProxyChanged", readSystemProxyMap())
                }
            }
        proxyChangeReceiver = receiver
        val filter = IntentFilter(Proxy.PROXY_CHANGE_ACTION)
        try {
            ContextCompat.registerReceiver(
                applicationContext,
                receiver,
                filter,
                ContextCompat.RECEIVER_NOT_EXPORTED,
            )
        } catch (_: Exception) {
            proxyChangeReceiver = null
        }
    }

    private fun unregisterProxyChangeReceiver() {
        val receiver = proxyChangeReceiver ?: return
        proxyChangeReceiver = null
        try {
            applicationContext.unregisterReceiver(receiver)
        } catch (_: Exception) {
            // Receiver may already be unregistered during teardown.
        }
    }

    private fun formatHostPort(host: String?, port: Int): String? {
        val trimmed = host?.trim() ?: return null
        if (trimmed.isEmpty() || port <= 0 || port > 65535) return null
        return if (trimmed.contains(':') && !trimmed.startsWith('[')) {
            "[$trimmed]:$port"
        } else {
            "$trimmed:$port"
        }
    }

    private fun readSystemProxyMap(): Map<String, Any> {
        val payload = HashMap<String, Any>()
        var httpProxy: String? = null
        var httpsProxy: String? = null
        var pacUrl: String? = null
        val bypassList = ArrayList<String>()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                val cm = applicationContext.getSystemService(ConnectivityManager::class.java)
                val info = cm?.defaultProxy
                if (info != null) {
                    val endpoint = formatHostPort(info.host, info.port)
                    if (endpoint != null) {
                        httpProxy = endpoint
                        httpsProxy = endpoint
                    }
                    val pacUri = info.pacFileUrl
                    if (pacUri != Uri.EMPTY) {
                        val rawPac = pacUri.toString().trim()
                        if (rawPac.isNotEmpty()) {
                            pacUrl = rawPac
                        }
                    }
                    for (entry in info.exclusionList) {
                        val cleaned = entry.trim()
                        if (cleaned.isNotEmpty()) {
                            bypassList.add(cleaned)
                        }
                    }
                }
            } catch (_: Exception) {
                // Fall back to JVM system proxy properties below.
            }
        }

        if (httpProxy == null) {
            val host = System.getProperty("http.proxyHost")
            val port = System.getProperty("http.proxyPort")?.toIntOrNull() ?: -1
            httpProxy = formatHostPort(host, port)
        }
        if (httpsProxy == null) {
            val host = System.getProperty("https.proxyHost")
            val port = System.getProperty("https.proxyPort")?.toIntOrNull() ?: -1
            httpsProxy = formatHostPort(host, port) ?: httpProxy
        }
        if (bypassList.isEmpty()) {
            val nonProxy = System.getProperty("http.nonProxyHosts")?.trim()
            if (!nonProxy.isNullOrEmpty()) {
                nonProxy.split('|').forEach { entry ->
                    val cleaned = entry.trim()
                    if (cleaned.isNotEmpty()) {
                        bypassList.add(cleaned)
                    }
                }
            }
        }

        if (httpProxy != null) payload["httpProxy"] = httpProxy
        if (httpsProxy != null) payload["httpsProxy"] = httpsProxy
        if (pacUrl != null) payload["pacUrl"] = pacUrl
        if (bypassList.isNotEmpty()) payload["bypassList"] = bypassList
        payload["enabled"] = (httpProxy != null || httpsProxy != null || pacUrl != null)
        return payload
    }

    private fun readSystemAccentColorArgb(): Int? {
        return try {
            val rawColor =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    getColor(android.R.color.system_accent1_500)
                } else {
                    val tv = TypedValue()
                    if (theme.resolveAttribute(android.R.attr.colorAccent, tv, true)) {
                        tv.data
                    } else {
                        return null
                    }
                }
            (0xFF000000L or (rawColor.toLong() and 0x00FFFFFFL)).toInt()
        } catch (_: Exception) {
            null
        }
    }

    private fun requiredStoragePermissions(): Array<String> =
        when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ->
                arrayOf(Manifest.permission.READ_MEDIA_IMAGES)
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q ->
                arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M ->
                arrayOf(
                    Manifest.permission.READ_EXTERNAL_STORAGE,
                    Manifest.permission.WRITE_EXTERNAL_STORAGE,
                )
            else -> emptyArray()
        }

    private fun hasStoragePermissions(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return requiredStoragePermissions().all {
            checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun handleRequestStoragePermission(result: MethodChannel.Result) {
        if (hasStoragePermissions()) {
            result.success(true)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            result.success(true)
            return
        }
        if (pendingPermissionResult != null) {
            result.error("PERMISSION_BUSY", "已有权限请求在进行中", null)
            return
        }
        val missing =
            requiredStoragePermissions()
                .filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
                .toTypedArray()
        if (missing.isEmpty()) {
            result.success(true)
            return
        }
        pendingPermissionResult = result
        try {
            requestPermissions(missing, storagePermissionRequestCode)
        } catch (e: Exception) {
            pendingPermissionResult = null
            result.error("PERMISSION_FAILED", e.message, null)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != storagePermissionRequestCode) return
        val result = pendingPermissionResult
        pendingPermissionResult = null
        result?.success(hasStoragePermissions())
    }

    private fun handleOpenAppSettings(result: MethodChannel.Result) {
        try {
            val intent =
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.fromParts("package", packageName, null)
                }
            startActivity(intent)
            result.success(true)
        } catch (e: Exception) {
            result.error("OPEN_SETTINGS_FAILED", e.message, null)
        }
    }

    private fun handleSaveImage(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val bytes = call.argument<ByteArray>("bytes")
        val fileName = call.argument<String>("fileName") ?: ""
        val subDir = call.argument<String>("subDir") ?: ""
        if (bytes == null || bytes.isEmpty()) {
            result.error("EMPTY_BYTES", "图片字节为空", null)
            return
        }
        try {
            val location = saveImage(bytes, fileName, subDir)
            result.success(location)
        } catch (e: SecurityException) {
            result.error("PERMISSION_DENIED", e.message, null)
        } catch (e: Exception) {
            result.error("SAVE_FAILED", e.message, null)
        }
    }

    private fun handleCopyImage(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val bytes = call.argument<ByteArray>("bytes")
        if (bytes == null || bytes.isEmpty()) {
            result.error("EMPTY_BYTES", "图片字节为空", null)
            return
        }
        try {
            val uri = writeClipboardCache(bytes)
            val clipboard = getSystemService(ClipboardManager::class.java)
            clipboard.setPrimaryClip(ClipData.newUri(contentResolver, "image", uri))
            result.success(true)
        } catch (e: Exception) {
            result.error("COPY_FAILED", e.message, null)
        }
    }

    // / 唤起系统目录选择器；用户取消返回 null，选中返回 {uri, name}。
    private fun handlePickDirectory(result: MethodChannel.Result) {
        if (pendingPickResult != null) {
            result.error("PICK_BUSY", "已有目录选择在进行中", null)
            return
        }
        pendingPickResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, pickDirectoryRequestCode)
        } catch (e: Exception) {
            pendingPickResult = null
            result.error("PICK_FAILED", e.message, null)
        }
    }

    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?,
    ) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickDirectoryRequestCode) return
        val result = pendingPickResult
        pendingPickResult = null
        if (resultCode != RESULT_OK || data?.data == null) {
            result?.success(null)
            return
        }
        val uri = data.data!!
        try {
            contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
            result?.success(
                mapOf("uri" to uri.toString(), "name" to treeDisplayName(uri)),
            )
        } catch (e: Exception) {
            result?.error("PICK_FAILED", e.message, null)
        }
    }

    // / 查询已保存目录的可用状态：授权失效 (卸载/清理授权) 返回 null。
    private fun handleTreeInfo(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val uriString = call.argument<String>("uri") ?: ""
        if (uriString.isBlank()) {
            result.success(null)
            return
        }
        try {
            val uri = Uri.parse(uriString)
            if (!hasPersistedPermission(uri)) {
                result.success(null)
                return
            }
            result.success(mapOf("uri" to uriString, "name" to treeDisplayName(uri)))
        } catch (e: Exception) {
            result.success(null)
        }
    }

    // / 把 PNG 字节写入自选 SAF 目录树的 relativePath (子目录按需创建)。
    private fun handleSaveImageToTree(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val bytes = call.argument<ByteArray>("bytes")
        val treeUri = call.argument<String>("treeUri") ?: ""
        val relativePath = call.argument<String>("relativePath") ?: ""
        if (bytes == null || bytes.isEmpty()) {
            result.error("EMPTY_BYTES", "图片字节为空", null)
            return
        }
        if (treeUri.isBlank()) {
            result.error("NO_DIRECTORY", "未选择导出目录", null)
            return
        }
        try {
            val uri = Uri.parse(treeUri)
            if (!hasPersistedPermission(uri)) {
                result.error("PERMISSION_DENIED", "目录授权已失效，请重新选择导出目录", null)
                return
            }
            val location = saveToDocumentTree(bytes, null, uri, relativePath)
            result.success(location)
        } catch (e: SecurityException) {
            result.error("PERMISSION_DENIED", e.message, null)
        } catch (e: Exception) {
            result.error("SAVE_FAILED", e.message, null)
        }
    }

    private fun handleSaveMediaFile(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val bytes = call.argument<ByteArray>("bytes")
        val sourcePath = call.argument<String>("sourcePath")?.trim().orEmpty()
        val fileName = call.argument<String>("fileName") ?: ""
        val subDir = call.argument<String>("subDir") ?: ""
        val sourceFile = if (sourcePath.isNotEmpty()) File(sourcePath) else null
        if ((bytes == null || bytes.isEmpty()) && (sourceFile == null || !sourceFile.isFile)) {
            result.error("EMPTY_BYTES", "文件数据为空", null)
            return
        }
        try {
            val location = saveMediaFile(bytes, sourceFile, fileName, subDir)
            result.success(location)
        } catch (e: SecurityException) {
            result.error("PERMISSION_DENIED", e.message, null)
        } catch (e: Exception) {
            result.error("SAVE_FAILED", e.message, null)
        }
    }

    private fun handleSaveFileToTree(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val bytes = call.argument<ByteArray>("bytes")
        val sourcePath = call.argument<String>("sourcePath")?.trim().orEmpty()
        val treeUri = call.argument<String>("treeUri") ?: ""
        val relativePath = call.argument<String>("relativePath") ?: ""
        val sourceFile = if (sourcePath.isNotEmpty()) File(sourcePath) else null
        if ((bytes == null || bytes.isEmpty()) && (sourceFile == null || !sourceFile.isFile)) {
            result.error("EMPTY_BYTES", "文件数据为空", null)
            return
        }
        if (treeUri.isBlank()) {
            result.error("NO_DIRECTORY", "未选择导出目录", null)
            return
        }
        try {
            val uri = Uri.parse(treeUri)
            if (!hasPersistedPermission(uri)) {
                result.error("PERMISSION_DENIED", "目录授权已失效，请重新选择导出目录", null)
                return
            }
            val location = saveToDocumentTree(bytes, sourceFile, uri, relativePath)
            result.success(location)
        } catch (e: SecurityException) {
            result.error("PERMISSION_DENIED", e.message, null)
        } catch (e: Exception) {
            result.error("SAVE_FAILED", e.message, null)
        }
    }

    private fun handleOpenVideoPlayer(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val filePath = call.argument<String>("filePath")?.trim().orEmpty()
        val title = call.argument<String>("title")?.trim().orEmpty()
        val file = File(filePath)
        if (filePath.isEmpty() || !file.isFile) {
            result.error("NOT_FOUND", "视频文件不存在", null)
            return
        }
        try {
            val staged = ensureShareableFile(file)
            val intent =
                Intent(this, VideoPlayerActivity::class.java).apply {
                    putExtra(VideoPlayerActivity.EXTRA_FILE_PATH, staged.absolutePath)
                    putExtra(VideoPlayerActivity.EXTRA_TITLE, title.ifEmpty { file.name })
                }
            startActivity(intent)
            result.success(true)
        } catch (e: Exception) {
            result.error("OPEN_FAILED", e.message, null)
        }
    }

    private fun handleOpenFileExternal(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val filePath = call.argument<String>("filePath")?.trim().orEmpty()
        val file = File(filePath)
        if (filePath.isEmpty() || !file.isFile) {
            result.error("NOT_FOUND", "文件不存在", null)
            return
        }
        try {
            val shareable = ensureShareableFile(file)
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", shareable)
            val mime = mimeTypeForFileName(file.name)
            val intent =
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, mime)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            startActivity(Intent.createChooser(intent, file.name))
            result.success(true)
        } catch (e: Exception) {
            result.error("OPEN_FAILED", e.message, null)
        }
    }

    private fun ensureShareableFile(file: File): File {
        return try {
            FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            file
        } catch (_: Exception) {
            val dir = File(cacheDir, "shared_media")
            dir.mkdirs()
            val stale = dir.listFiles().orEmpty()
            stale.sortedByDescending { it.lastModified() }.drop(7).forEach { it.delete() }
            val safeName = sanitizeFileName(file.name)
            val target = File(dir, "${System.currentTimeMillis()}_$safeName")
            file.inputStream().use { input ->
                target.outputStream().use { output ->
                    input.copyTo(output)
                }
            }
            target
        }
    }

    private fun mimeTypeForFileName(fileName: String): String {
        val lower = fileName.lowercase()
        return when {
            lower.endsWith(".png") -> "image/png"
            lower.endsWith(".gif") -> "image/gif"
            lower.endsWith(".webp") -> "image/webp"
            lower.endsWith(".jpg") || lower.endsWith(".jpeg") -> "image/jpeg"
            lower.endsWith(".bmp") -> "image/bmp"
            lower.endsWith(".svg") -> "image/svg+xml"
            lower.endsWith(".mp4") || lower.endsWith(".m4v") -> "video/mp4"
            lower.endsWith(".webm") -> "video/webm"
            lower.endsWith(".mov") -> "video/quicktime"
            lower.endsWith(".mkv") -> "video/x-matroska"
            lower.endsWith(".avi") -> "video/x-msvideo"
            lower.endsWith(".mp3") -> "audio/mpeg"
            lower.endsWith(".wav") -> "audio/wav"
            lower.endsWith(".ogg") -> "audio/ogg"
            lower.endsWith(".flac") -> "audio/flac"
            lower.endsWith(".m4a") -> "audio/mp4"
            lower.endsWith(".pdf") -> "application/pdf"
            lower.endsWith(".zip") -> "application/zip"
            lower.endsWith(".json") || lower.endsWith(".jsonl") -> "application/json"
            lower.endsWith(".txt") || lower.endsWith(".md") || lower.endsWith(".log") ||
                lower.endsWith(".py") || lower.endsWith(".dart") || lower.endsWith(".yaml") ||
                lower.endsWith(".yml") || lower.endsWith(".csv") || lower.endsWith(".sh") -> "text/plain"
            else -> {
                val ext = fileName.substringAfterLast('.', "").lowercase()
                if (ext.isNotEmpty()) {
                    android.webkit.MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                        ?: "application/octet-stream"
                } else {
                    "application/octet-stream"
                }
            }
        }
    }

    private fun writePayloadToStream(
        bytes: ByteArray?,
        sourceFile: File?,
        out: java.io.OutputStream,
    ) {
        if (sourceFile != null && sourceFile.isFile) {
            sourceFile.inputStream().use { input -> input.copyTo(out) }
        } else if (bytes != null) {
            out.write(bytes)
        } else {
            throw IllegalStateException("文件数据为空")
        }
    }

    // / 通用媒体/文件保存：图片写 Pictures、视频写 Movies、其他文件写 Downloads，保持真实后缀与 MIME。
    private fun saveMediaFile(
        bytes: ByteArray?,
        sourceFile: File?,
        fileName: String,
        subDir: String,
    ): String {
        val fallbackName = sourceFile?.name ?: "file_${System.currentTimeMillis()}.bin"
        val cleanName = sanitizeFileName(if (fileName.isBlank()) fallbackName else fileName)
        val mimeType = mimeTypeForFileName(cleanName)
        val isImage = mimeType.startsWith("image/")
        val isVideo = mimeType.startsWith("video/")
        val cleanSubDir = subDir.trim('/').replace('\\', '/')

        val basePublicDirName =
            when {
                isImage -> Environment.DIRECTORY_PICTURES
                isVideo -> Environment.DIRECTORY_MOVIES
                else -> Environment.DIRECTORY_DOWNLOADS
            }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val relativePath =
                if (cleanSubDir.isBlank()) basePublicDirName else "$basePublicDirName/$cleanSubDir"
            val collectionUri =
                when {
                    isImage -> MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                    isVideo -> MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                    else -> MediaStore.Downloads.EXTERNAL_CONTENT_URI
                }
            val values =
                ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, cleanName)
                    put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                    put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
            val resolver = contentResolver
            val uri =
                resolver.insert(collectionUri, values)
                    ?: throw IllegalStateException("MediaStore insert 失败")
            try {
                resolver.openOutputStream(uri)?.use { writePayloadToStream(bytes, sourceFile, it) }
                    ?: throw IllegalStateException("无法打开媒体库输出流")
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            val update =
                ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                }
            resolver.update(uri, update, null, null)
            return "$relativePath/$cleanName"
        }

        if (checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE)
            != PackageManager.PERMISSION_GRANTED
        ) {
            throw SecurityException("缺少存储权限 (WRITE_EXTERNAL_STORAGE)")
        }
        val publicRoot = Environment.getExternalStoragePublicDirectory(basePublicDirName)
        val dir = if (cleanSubDir.isBlank()) publicRoot else File(publicRoot, cleanSubDir)
        dir.mkdirs()
        if (!dir.isDirectory) {
            throw IllegalStateException("无法创建公共导出目录")
        }
        val dotIdx = cleanName.lastIndexOf('.')
        val ext = if (dotIdx > 0) cleanName.substring(dotIdx) else ""
        val baseName = if (dotIdx > 0) cleanName.substring(0, dotIdx) else cleanName
        val existingNames = dir.listFiles()?.map { it.name }?.toSet().orEmpty()
        val candidate =
            generateSequence(0) { it + 1 }
                .map { index -> if (index == 0) cleanName else "${baseName}_$index$ext" }
                .first { it !in existingNames }
        val target = File(dir, candidate)
        target.parentFile?.mkdirs()
        FileOutputStream(target).use { writePayloadToStream(bytes, sourceFile, it) }
        android.media.MediaScannerConnection.scanFile(
            this,
            arrayOf(target.absolutePath),
            arrayOf(mimeType),
            null,
        )
        return target.absolutePath
    }

    // / 把图片/动图字节写入公共图片媒体库，返回人类可读的展示路径。
    private fun saveImage(
        bytes: ByteArray,
        fileName: String,
        subDir: String,
    ): String {
        val cleanName =
            sanitizeFileName(
                if (fileName.isBlank()) "image_${System.currentTimeMillis()}.png" else fileName,
            )
        val mimeType = mimeTypeForFileName(cleanName)
        val cleanSubDir = subDir.trim('/').replace('\\', '/')

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val relativePath =
                if (cleanSubDir.isBlank()) {
                    Environment.DIRECTORY_PICTURES
                } else {
                    "${Environment.DIRECTORY_PICTURES}/$cleanSubDir"
                }
            val values =
                ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, cleanName)
                    put(MediaStore.Images.Media.MIME_TYPE, mimeType)
                    put(MediaStore.Images.Media.RELATIVE_PATH, relativePath)
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
            val resolver = contentResolver
            val uri =
                resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    ?: throw IllegalStateException("MediaStore insert 失败")
            try {
                resolver.openOutputStream(uri)?.use { it.write(bytes) }
                    ?: throw IllegalStateException("无法打开媒体库输出流")
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            val update =
                ContentValues().apply {
                    put(MediaStore.Images.Media.IS_PENDING, 0)
                }
            resolver.update(uri, update, null, null)
            return if (cleanSubDir.isBlank()) {
                "${Environment.DIRECTORY_PICTURES}/$cleanName"
            } else {
                "${Environment.DIRECTORY_PICTURES}/$cleanSubDir/$cleanName"
            }
        }

        // Android 9 及以下：媒体库插入需要 WRITE_EXTERNAL_STORAGE 权限。
        // 权限缺失时明确报错，由 Dart 侧回退 SAF 单文件导出。
        if (checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE)
            != PackageManager.PERMISSION_GRANTED
        ) {
            throw SecurityException("缺少存储权限 (WRITE_EXTERNAL_STORAGE)")
        }
        val dir =
            if (cleanSubDir.isBlank()) {
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
            } else {
                File(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
                    cleanSubDir,
                )
            }
        dir.mkdirs()
        if (!dir.isDirectory) {
            throw IllegalStateException("无法创建公共图片目录")
        }
        val dotIdx = cleanName.lastIndexOf('.')
        val ext = if (dotIdx > 0) cleanName.substring(dotIdx) else ".png"
        val baseName = if (dotIdx > 0) cleanName.substring(0, dotIdx) else cleanName
        val existingNames =
            dir
                .listFiles()
                ?.map { it.name }
                ?.toSet()
                .orEmpty()
        val candidate =
            generateSequence(0) { it + 1 }
                .map { index -> if (index == 0) cleanName else "${baseName}_$index$ext" }
                .first { it !in existingNames }
        val target = File(dir, candidate)
        target.parentFile?.mkdirs()
        FileOutputStream(target).use { it.write(bytes) }
        android.media.MediaScannerConnection.scanFile(
            this,
            arrayOf(target.absolutePath),
            arrayOf(mimeType),
            null,
        )
        return target.absolutePath
    }

    // / SAF 目录树写入：relativePath 形如 "2026-09/model/name.png" (目录段按需创建)。
    // / 同名冲突由 DocumentsProvider 自动改名 ("name (1).png")，绝不覆盖。
    private fun saveToDocumentTree(
        bytes: ByteArray?,
        sourceFile: File?,
        treeUri: Uri,
        relativePath: String,
    ): String {
        val resolver = contentResolver
        var docUri =
            DocumentsContract.buildDocumentUriUsingTree(
                treeUri,
                DocumentsContract.getTreeDocumentId(treeUri),
            )
        val segments = relativePath.replace('\\', '/').split('/').filter { it.isNotBlank() }
        for ((index, segment) in segments.withIndex()) {
            val isFile = index == segments.lastIndex
            if (isFile) {
                val fileUri =
                    DocumentsContract.createDocument(
                        resolver,
                        docUri,
                        mimeTypeForFileName(segment),
                        segment,
                    )
                        ?: throw IllegalStateException("无法创建文件 $segment")
                resolver.openOutputStream(fileUri)?.use { writePayloadToStream(bytes, sourceFile, it) }
                    ?: throw IllegalStateException("无法打开文件输出流")
                val finalName = queryDisplayName(fileUri) ?: segment
                return buildString {
                    append(treeDisplayName(treeUri))
                    append('/')
                    for (i in 0 until index) {
                        append(segments[i])
                        append('/')
                    }
                    append(finalName)
                }
            }
            val childUri = findChildDirectory(resolver, docUri, segment)
            docUri =
                childUri
                    ?: DocumentsContract.createDocument(
                        resolver,
                        docUri,
                        DocumentsContract.Document.MIME_TYPE_DIR,
                        segment,
                    )
                    ?: throw IllegalStateException("无法创建子目录 $segment")
        }
        throw IllegalArgumentException("导出路径为空")
    }

    // / 在文档目录下查找同名子目录，不存在返回 null。
    private fun findChildDirectory(
        resolver: android.content.ContentResolver,
        parentDocUri: Uri,
        name: String,
    ): Uri? {
        val childrenUri =
            DocumentsContract.buildChildDocumentsUriUsingTree(
                parentDocUri,
                DocumentsContract.getDocumentId(parentDocUri),
            )
        resolver
            .query(
                childrenUri,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                ),
                null,
                null,
                null,
            )?.use { cursor ->
                val idIndex = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameIndex = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                while (cursor.moveToNext()) {
                    if (nameIndex >= 0 && cursor.getString(nameIndex) == name) {
                        val docId = cursor.getString(idIndex)
                        return DocumentsContract.buildDocumentUriUsingTree(parentDocUri, docId)
                    }
                }
            }
        return null
    }

    // / 查询文档的真实显示名 (SAF 重名自动改名后以它为准)。
    private fun queryDisplayName(docUri: Uri): String? =
        try {
            contentResolver
                .query(
                    docUri,
                    arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
                    null,
                    null,
                    null,
                )?.use { cursor ->
                    if (cursor.moveToFirst()) cursor.getString(0) else null
                }
        } catch (e: Exception) {
            null
        }

    // / 目录树的友好名称：优先 DocumentsProvider 显示名，回退 URI 尾段。
    private fun treeDisplayName(treeUri: Uri): String {
        try {
            val rootId = DocumentsContract.getTreeDocumentId(treeUri)
            val rootUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, rootId)
            queryDisplayName(rootUri)?.let { return it }
        } catch (e: Exception) {
            // 落到 URI 尾段回退
        }
        val lastSegment = treeUri.lastPathSegment ?: return "已选文件夹"
        val afterVolume = lastSegment.substringAfter(':', lastSegment)
        return if (afterVolume.isBlank()) "已选文件夹" else afterVolume
    }

    // / 授权是否仍然有效 (用户可能在系统设置里撤销了目录授权)。
    private fun hasPersistedPermission(uri: Uri): Boolean =
        contentResolver.persistedUriPermissions.any {
            it.uri.toString() == uri.toString() && it.isWritePermission
        }

    // / 复制图像专用缓存：写入字节并返回 FileProvider URI。
    // / 只保留最近 8 个文件，避免剪贴板临时图无限堆积。
    private fun writeClipboardCache(bytes: ByteArray): Uri {
        val dir = File(cacheDir, clipboardDirName)
        dir.mkdirs()
        val stale = dir.listFiles().orEmpty()
        stale.sortedByDescending { it.lastModified() }.drop(7).forEach { it.delete() }
        val file = File(dir, "image_${System.currentTimeMillis()}.png")
        file.writeBytes(bytes)
        return FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
    }

    // / 净化文件名：去掉路径分隔符与非法字符，防止越出目标子目录。
    private fun sanitizeFileName(name: String): String {
        val cleaned = name.replace('/', '_').replace('\\', '_').trim()
        return if (cleaned.isBlank()) "image_${System.currentTimeMillis()}.png" else cleaned
    }
}
