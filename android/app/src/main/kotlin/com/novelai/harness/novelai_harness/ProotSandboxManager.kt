package com.novelai.harness.novelai_harness

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.system.Os
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.EOFException
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.net.URL
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.locks.ReentrantReadWriteLock
import java.util.zip.GZIPInputStream
import javax.net.ssl.HttpsURLConnection

/**
 * Android 无 Root 微型 Linux 沙箱管理器（PRoot + Ubuntu Base / Alpine rootfs）。
 *
 * - 利用 `jniLibs/<abi>/libproot_exec.so` 与 `libproot_loader.so`（随 `useLegacyPackaging = true`
 *   解压至可执行 `nativeLibraryDir`），配合 `PROOT_LOADER` 绕过 Android 10+ W^X 限制；
 * - 按需下载官方 rootfs（Ubuntu Base 24.04.5 或 Alpine 3.21.3）至应用私有目录并校验 HTTPS、
 *   Content-Length 与 SHA-256 摘要，安全流式解压并完整保留符号链接与可执行位；
 * - 绑定挂载统一工作区目录至容器内 `/workspace`，供 Agent 与桌面端共用同一套 Shell + 文件工具协议。
 */
class ProotSandboxManager(private val context: Context) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newCachedThreadPool()
    private val activeExecs = ConcurrentHashMap<String, ExecHandle>()
    private val distroLocks = ConcurrentHashMap<String, ReentrantReadWriteLock>()
    private val distroBusyFlags = ConcurrentHashMap<String, AtomicBoolean>()

    private class ExecHandle(
        val distro: String,
        val cancelled: AtomicBoolean = AtomicBoolean(false),
        @Volatile var process: Process? = null,
    )

    private data class DownloadSpec(
        val url: String,
        val expectedSha256: String,
    )

    private class BoundedOutputBuffer(private val maxBytes: Int) {
        private val out = ByteArrayOutputStream()
        private var total = 0
        private var truncated = false

        @Synchronized
        fun write(buf: ByteArray, offset: Int, length: Int) {
            if (length <= 0) return
            val remaining = maxBytes - total
            if (remaining > 0) {
                val toWrite = minOf(length, remaining)
                out.write(buf, offset, toWrite)
                total += toWrite
            }
            if (length > remaining && !truncated) {
                truncated = true
                out.write("\n...[输出已截断]...\n".toByteArray(StandardCharsets.UTF_8))
            }
        }

        @Synchronized
        fun toUtf8String(): String = out.toString(StandardCharsets.UTF_8.name())
    }

    companion object {
        private const val TAG = "ProotSandboxManager"
        const val CHANNEL_NAME = "novelai_harness/proot_workspace"
        private const val MAX_OUTPUT_BYTES = 256 * 1024
        private const val READY_MARKER = ProotRootfsSwapper.READY_MARKER
        private const val S_IFMT = 0xF000
        private const val S_IFREG = 0x8000
        private const val S_IFDIR = 0x4000
        private const val S_IFLNK = 0xA000
        private val SHA256_HEX_REGEX = Regex("^[0-9a-fA-F]{64}$")

        // 官方发行版固定 SHA-256 校验摘要（Ubuntu Base 24.04.5 / Alpine 3.21.3）
        private const val UBUNTU_ARM64_URL =
            "https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/ubuntu-base-24.04.5-base-arm64.tar.gz"
        private const val UBUNTU_ARM64_SHA256 =
            "a91d5a93010193712d346d761372b7c9db6dfcf093893161c64ca107f05914f2"

        private const val UBUNTU_X86_64_URL =
            "https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/ubuntu-base-24.04.5-base-amd64.tar.gz"
        private const val UBUNTU_X86_64_SHA256 =
            "e77b6f10c2590cef872b33ee9f635a0e3fd1f57fb074c0e52b5c7f56147a0c86"

        private const val ALPINE_ARM64_URL =
            "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/aarch64/alpine-minirootfs-3.21.3-aarch64.tar.gz"
        private const val ALPINE_ARM64_SHA256 =
            "ead8a4b37867bd19e7417dd078748e2312c0aea364403d96758d63ea8ff261ea"

        private const val ALPINE_X86_64_URL =
            "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/x86_64/alpine-minirootfs-3.21.3-x86_64.tar.gz"
        private const val ALPINE_X86_64_SHA256 =
            "1a694899e406ce55d32334c47ac0b2efb6c06d7e878102d1840892ad44cd5239"
    }

    fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStatus" -> {
                val distro = normalizeDistro(call.argument<String>("distro"))
                ioExecutor.execute {
                    val status = buildStatusMap(distro)
                    postSuccess(result, status)
                }
            }
            "setupRootfs" -> {
                val distro = normalizeDistro(call.argument<String>("distro"))
                val customUrl = call.argument<String>("customUrl")?.trim().orEmpty()
                val expectedSha256 = call.argument<String>("expectedSha256")?.trim().orEmpty()
                runDistroLifecycleOp(
                    distro = distro,
                    errorCode = "SETUP_FAILED",
                    defaultErrorMessage = "初始化微型 Linux 环境失败",
                    result = result,
                ) {
                    setupRootfsSync(distro, customUrl, expectedSha256)
                }
            }
            "resetRootfs" -> {
                val distro = normalizeDistro(call.argument<String>("distro"))
                runDistroLifecycleOp(
                    distro = distro,
                    errorCode = "RESET_FAILED",
                    defaultErrorMessage = "清理微型 Linux 环境失败",
                    result = result,
                ) {
                    resetRootfsSync(distro)
                }
            }
            "exec" -> {
                val distro = normalizeDistro(call.argument<String>("distro"))
                val command = call.argument<String>("command").orEmpty()
                val workingDir = call.argument<String>("workingDir").orEmpty()
                val workspaceDirPath = call.argument<String>("workspaceDir").orEmpty()
                val execId = call.argument<String>("execId")?.trim().orEmpty()
                    .ifEmpty { UUID.randomUUID().toString() }
                val timeoutMs = (call.argument<Number>("timeoutMs")?.toLong() ?: 60_000L)
                    .coerceIn(1_000L, 300_000L)
                if (command.isBlank()) {
                    result.error("INVALID_ARGS", "command 不能为空", null)
                    return
                }
                val handle = ExecHandle(distro)
                activeExecs[execId] = handle
                ioExecutor.execute {
                    try {
                        val execResult = execSync(
                            distro = distro,
                            command = command,
                            relativeWorkingDir = workingDir,
                            workspaceDirOverride = workspaceDirPath,
                            timeoutMs = timeoutMs,
                            execId = execId,
                            handle = handle,
                        )
                        postSuccess(result, execResult)
                    } catch (e: Exception) {
                        postError(result, "EXEC_FAILED", e.message ?: "执行 Linux 命令失败")
                    } finally {
                        activeExecs.remove(execId, handle)
                    }
                }
            }
            "cancelExec" -> {
                val execId = call.argument<String>("execId")?.trim().orEmpty()
                val cancelled = cancelExec(execId)
                result.success(cancelled)
            }
            "cancelAll" -> {
                val count = cancelAll()
                result.success(count)
            }
            else -> result.notImplemented()
        }
    }

    private fun lockForDistro(distro: String): ReentrantReadWriteLock {
        val existing = distroLocks[distro]
        if (existing != null) return existing
        val created = ReentrantReadWriteLock(true)
        return distroLocks.putIfAbsent(distro, created) ?: created
    }

    private fun busyFlagForDistro(distro: String): AtomicBoolean {
        val existing = distroBusyFlags[distro]
        if (existing != null) return existing
        val created = AtomicBoolean(false)
        return distroBusyFlags.putIfAbsent(distro, created) ?: created
    }

    private fun isDistroBusy(distro: String): Boolean = busyFlagForDistro(distro).get()

    private fun runDistroLifecycleOp(
        distro: String,
        errorCode: String,
        defaultErrorMessage: String,
        result: MethodChannel.Result,
        operation: () -> Unit,
    ) {
        val busyFlag = busyFlagForDistro(distro)
        if (!busyFlag.compareAndSet(false, true)) {
            result.error("DISTRO_BUSY", "微型 Linux 环境 ($distro) 正在初始化或重置中，请稍候。", null)
            return
        }
        try {
            ioExecutor.execute {
                var status: Map<String, Any?>? = null
                var failure: Exception? = null
                try {
                    operation()
                    status = buildStatusMap(distro, assumeIdle = true)
                } catch (e: Exception) {
                    failure = e
                } finally {
                    busyFlag.set(false)
                }
                val err = failure
                if (err != null) {
                    postError(result, errorCode, err.message ?: defaultErrorMessage)
                } else {
                    postSuccess(result, status)
                }
            }
        } catch (e: Exception) {
            busyFlag.set(false)
            result.error(errorCode, e.message ?: defaultErrorMessage, null)
        }
    }

    private fun cancelExecsForDistro(distro: String) {
        val keys = activeExecs.keys.toList()
        for (key in keys) {
            val handle = activeExecs[key] ?: continue
            if (handle.distro != distro) continue
            if (activeExecs.remove(key, handle)) {
                handle.cancelled.set(true)
                handle.process?.let { destroyProcessCompat(it) }
            }
        }
    }

    fun cancelExec(execId: String): Boolean {
        if (execId.isEmpty()) return false
        val handle = activeExecs.remove(execId) ?: return false
        handle.cancelled.set(true)
        handle.process?.let { destroyProcessCompat(it) }
        return true
    }

    fun cancelAll(): Int {
        var count = 0
        val keys = activeExecs.keys.toList()
        for (key in keys) {
            val handle = activeExecs.remove(key) ?: continue
            handle.cancelled.set(true)
            handle.process?.let { destroyProcessCompat(it) }
            count++
        }
        return count
    }

    private fun destroyProcessCompat(process: Process) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            process.destroyForcibly()
        } else {
            process.destroy()
        }
    }

    private fun isProcessAliveCompat(process: Process): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            return process.isAlive
        }
        return try {
            process.exitValue()
            false
        } catch (_: IllegalThreadStateException) {
            true
        }
    }

    private fun waitForProcessCompat(process: Process, timeout: Long, unit: TimeUnit): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            return process.waitFor(timeout, unit)
        }
        val deadlineNanos = System.nanoTime() + unit.toNanos(timeout.coerceAtLeast(0L))
        while (true) {
            if (!isProcessAliveCompat(process)) return true
            val remainingMs = TimeUnit.NANOSECONDS.toMillis(deadlineNanos - System.nanoTime())
            if (remainingMs <= 0L) return !isProcessAliveCompat(process)
            Thread.sleep(minOf(remainingMs, 50L))
        }
    }

    fun shutdown() {
        cancelAll()
        ioExecutor.shutdownNow()
    }

    private fun postSuccess(result: MethodChannel.Result, value: Any?) {
        mainHandler.post { result.success(value) }
    }

    private fun postError(result: MethodChannel.Result, code: String, message: String) {
        mainHandler.post { result.error(code, message, null) }
    }

    private fun normalizeDistro(raw: String?): String =
        if (raw?.trim()?.lowercase() == "alpine") "alpine" else "ubuntu"

    private fun detectSupportedAbi(): String? {
        for (abi in Build.SUPPORTED_ABIS) {
            if (abi == "arm64-v8a" || abi == "x86_64") {
                return abi
            }
        }
        return null
    }

    private fun prootExecFile(): File = File(context.applicationInfo.nativeLibraryDir, "libproot_exec.so")

    private fun prootLoaderFile(): File = File(context.applicationInfo.nativeLibraryDir, "libproot_loader.so")

    private fun rootfsBaseDir(): File = File(context.filesDir, "linux_rootfs")

    private fun rootfsDirFor(distro: String): File = File(rootfsBaseDir(), distro)

    private fun defaultWorkspaceDir(): File =
        File(context.filesDir, "agent_workspace").apply { mkdirs() }

    private fun prootTmpDir(): File =
        File(context.cacheDir, "proot_tmp").apply { mkdirs() }

    private fun lstatTypeBits(file: File): Int? =
        try {
            Os.lstat(file.absolutePath).st_mode and S_IFMT
        } catch (_: Exception) {
            null
        }

    private val rootfsSwapper = ProotRootfsSwapper(
        object : RootfsFsOps {
            override fun lstatTypeBits(file: File): Int? = this@ProotSandboxManager.lstatTypeBits(file)

            override fun chmod(file: File, mode: Int) {
                Os.chmod(file.absolutePath, mode)
            }

            override fun removeNoFollow(file: File): Boolean = deletePathEvenIfBrokenSymlink(file)

            override fun listFiles(dir: File): Array<File>? = dir.listFiles()

            override fun rename(source: File, target: File): Boolean = source.renameTo(target)

            override fun logWarn(message: String, error: Throwable?) {
                if (error != null) {
                    Log.w(TAG, message, error)
                } else {
                    Log.w(TAG, message)
                }
            }
        },
    )

    private fun isInstalled(distro: String): Boolean =
        rootfsSwapper.isValidRootfsDir(rootfsDirFor(distro))

    private fun tryRecoverPendingBackup(distro: String): Boolean {
        val writeLock = lockForDistro(distro).writeLock()
        if (!writeLock.tryLock()) {
            return false
        }
        return try {
            if (isDistroBusy(distro)) {
                false
            } else {
                rootfsSwapper.recoverPendingBackup(rootfsDirFor(distro), backupDirFor(distro))
            }
        } finally {
            writeLock.unlock()
        }
    }

    private fun buildStatusMap(
        distro: String,
        assumeIdle: Boolean = false,
    ): Map<String, Any?> {
        val abi = detectSupportedAbi()
        val hasBinaries = prootExecFile().isFile && prootLoaderFile().isFile
        val rootfsDir = rootfsDirFor(distro)
        val workspaceDir = defaultWorkspaceDir()
        var busy = !assumeIdle && isDistroBusy(distro)
        var installed = false
        var sizeBytes = 0L
        if (!busy) {
            if (assumeIdle) {
                installed = isInstalled(distro)
                sizeBytes = if (installed) computeDirectorySize(rootfsDir) else 0L
            } else {
                val readLock = lockForDistro(distro).readLock()
                var needsRecoveryCheck = false
                if (readLock.tryLock()) {
                    try {
                        if (isDistroBusy(distro)) {
                            busy = true
                        } else {
                            installed = isInstalled(distro)
                            if (installed) {
                                sizeBytes = computeDirectorySize(rootfsDir)
                            } else if (rootfsSwapper.isValidRootfsDir(backupDirFor(distro))) {
                                needsRecoveryCheck = true
                            }
                        }
                    } finally {
                        readLock.unlock()
                    }
                } else {
                    busy = true
                }
                if (needsRecoveryCheck && tryRecoverPendingBackup(distro)) {
                    if (readLock.tryLock()) {
                        try {
                            if (isDistroBusy(distro)) {
                                busy = true
                            } else {
                                installed = isInstalled(distro)
                                sizeBytes = if (installed) computeDirectorySize(rootfsDir) else 0L
                            }
                        } finally {
                            readLock.unlock()
                        }
                    } else {
                        busy = true
                    }
                }
            }
        }
        return mapOf(
            "supported" to (abi != null && hasBinaries),
            "abi" to (abi ?: Build.SUPPORTED_ABIS.firstOrNull().orEmpty()),
            "hasProotBinaries" to hasBinaries,
            "distro" to distro,
            "installed" to installed,
            "busy" to busy,
            "rootfsDir" to rootfsDir.absolutePath,
            "workspaceDir" to workspaceDir.absolutePath,
            "rootfsSizeBytes" to sizeBytes,
        )
    }

    private fun resolveDownloadSpec(
        distro: String,
        abi: String,
        customUrl: String,
        expectedSha256: String,
    ): DownloadSpec {
        if (customUrl.isNotEmpty()) {
            val normalizedHash = expectedSha256.trim().lowercase()
            if (!SHA256_HEX_REGEX.matches(normalizedHash)) {
                throw IllegalArgumentException(
                    "自定义 rootfs 下载地址必须提供合法的 64 位十六进制 SHA-256 校验值。",
                )
            }
            return DownloadSpec(url = customUrl, expectedSha256 = normalizedHash)
        }
        return when (distro) {
            "alpine" -> when (abi) {
                "arm64-v8a" -> DownloadSpec(ALPINE_ARM64_URL, ALPINE_ARM64_SHA256)
                "x86_64" -> DownloadSpec(ALPINE_X86_64_URL, ALPINE_X86_64_SHA256)
                else -> throw IllegalStateException("不支持的设备架构: $abi")
            }
            else -> when (abi) {
                "arm64-v8a" -> DownloadSpec(UBUNTU_ARM64_URL, UBUNTU_ARM64_SHA256)
                "x86_64" -> DownloadSpec(UBUNTU_X86_64_URL, UBUNTU_X86_64_SHA256)
                else -> throw IllegalStateException("不支持的设备架构: $abi")
            }
        }
    }

    private fun backupDirFor(distro: String): File =
        File(rootfsBaseDir(), "${distro}_backup")

    private fun resetRootfsSync(distro: String) {
        cancelExecsForDistro(distro)
        val writeLock = lockForDistro(distro).writeLock()
        writeLock.lock()
        try {
            rootfsSwapper.resetRootfs(rootfsDirFor(distro), backupDirFor(distro))
        } finally {
            writeLock.unlock()
        }
    }

    private fun setupRootfsSync(distro: String, customUrl: String, expectedSha256: String) {
        val abi = detectSupportedAbi()
            ?: throw IllegalStateException("当前设备架构不受支持（仅支持 arm64-v8a / x86_64）。")
        if (!prootExecFile().isFile || !prootLoaderFile().isFile) {
            throw IllegalStateException("缺少 PRoot 原生运行组件（libproot_exec.so / libproot_loader.so）。")
        }

        val spec = resolveDownloadSpec(distro, abi, customUrl, expectedSha256)
        val uniqueSuffix = UUID.randomUUID().toString()
        val tmpArchive = File(context.cacheDir, "rootfs_${distro}_$uniqueSuffix.tar.gz")
        val stagingDir = File(rootfsBaseDir(), "${distro}_staging_$uniqueSuffix")
        val finalDir = rootfsDirFor(distro)
        val backupDir = backupDirFor(distro)

        try {
            downloadFile(spec.url, tmpArchive, spec.expectedSha256)
            stagingDir.mkdirs()
            extractTarGz(tmpArchive, stagingDir)
            configureRootfs(stagingDir, distro)
            File(stagingDir, READY_MARKER).writeText("distro=$distro\nabi=$abi\n")

            cancelExecsForDistro(distro)
            val writeLock = lockForDistro(distro).writeLock()
            writeLock.lock()
            try {
                rootfsSwapper.activateStagingRootfs(
                    stagingDir = stagingDir,
                    finalDir = finalDir,
                    backupDir = backupDir,
                )
            } finally {
                writeLock.unlock()
            }
        } catch (e: Exception) {
            if (lstatTypeBits(stagingDir) != null) {
                val cleaned = deleteRecursivelySafe(stagingDir)
                if (!cleaned || lstatTypeBits(stagingDir) != null) {
                    val msg = "清理失败的 staging 目录失败: ${stagingDir.absolutePath}"
                    Log.w(TAG, msg)
                    e.addSuppressed(IOException(msg))
                }
            }
            throw e
        } finally {
            if (tmpArchive.exists() && !tmpArchive.delete()) {
                Log.w(TAG, "清理临时 rootfs 归档失败: ${tmpArchive.absolutePath}")
            }
        }
    }

    private fun ensureSyntheticProc(rootfsDir: File) {
        val procDir = File(rootfsDir, "proc")
        if (lstatTypeBits(procDir) == S_IFLNK) {
            deletePathEvenIfBrokenSymlink(procDir)
        }
        if (!procDir.exists()) {
            procDir.mkdirs()
        }
        try {
            Os.chmod(procDir.absolutePath, 0x1C0)
        } catch (e: Exception) {
            Log.w(TAG, "调整虚拟 /proc 目录可写权限失败: ${procDir.absolutePath}", e)
        }

        val cpuCount = Runtime.getRuntime().availableProcessors().coerceAtLeast(1)
        val arch = Build.SUPPORTED_ABIS.firstOrNull() ?: "aarch64"
        val cpuInfo = buildString {
            for (i in 0 until cpuCount) {
                append("processor\t: ").append(i).append('\n')
                append("model name\t: ").append(arch).append(" virtual processor\n")
                append("Features\t: fp asimd\n")
                append("CPU architecture: 8\n\n")
            }
        }

        var memTotalKb = 4L * 1024L * 1024L
        var memAvailKb = 2L * 1024L * 1024L
        try {
            val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            if (am != null) {
                val memInfo = ActivityManager.MemoryInfo()
                am.getMemoryInfo(memInfo)
                if (memInfo.totalMem > 0L) {
                    memTotalKb = memInfo.totalMem / 1024L
                }
                if (memInfo.availMem > 0L) {
                    memAvailKb = memInfo.availMem / 1024L
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "读取系统内存信息失败，将使用默认虚拟 /proc/meminfo 数值", e)
        }
        val memInfoText =
            "MemTotal:       $memTotalKb kB\n" +
                "MemFree:        $memAvailKb kB\n" +
                "MemAvailable:   $memAvailKb kB\n" +
                "Buffers:        0 kB\n" +
                "Cached:         0 kB\n" +
                "SwapTotal:      0 kB\n" +
                "SwapFree:       0 kB\n"

        val statText = buildString {
            append("cpu  0 0 0 0 0 0 0 0 0 0\n")
            for (i in 0 until cpuCount) {
                append("cpu").append(i).append(" 0 0 0 0 0 0 0 0 0 0\n")
            }
            append("intr 0\n")
            append("ctxt 0\n")
            append("btime 1700000000\n")
            append("processes 1\n")
            append("procs_running 1\n")
            append("procs_blocked 0\n")
        }

        val uptimeSec = (SystemClock.elapsedRealtime() / 1000L).coerceAtLeast(1L)
        val entries = mapOf(
            "cpuinfo" to cpuInfo,
            "meminfo" to memInfoText,
            "stat" to statText,
            "uptime" to "$uptimeSec.00 $uptimeSec.00\n",
            "version" to "Linux version 5.15.0-proot (salttoast@android) #1 SMP PREEMPT\n",
            "loadavg" to "0.00 0.00 0.00 1/1 1\n",
        )
        for ((name, content) in entries) {
            val target = File(procDir, name)
            if (lstatTypeBits(target) == S_IFLNK) {
                deletePathEvenIfBrokenSymlink(target)
            }
            try {
                if (target.exists()) {
                    Os.chmod(target.absolutePath, 0x180)
                }
            } catch (e: Exception) {
                Log.w(TAG, "调整虚拟 /proc/$name 可写权限失败: ${target.absolutePath}", e)
            }
            target.writeText(content, StandardCharsets.UTF_8)
            try {
                Os.chmod(target.absolutePath, 0x124)
            } catch (e: Exception) {
                Log.w(TAG, "设置虚拟 /proc/$name 只读权限失败: ${target.absolutePath}", e)
            }
        }
        try {
            Os.chmod(procDir.absolutePath, 0x16D)
        } catch (e: Exception) {
            Log.w(TAG, "设置虚拟 /proc 目录只读权限失败: ${procDir.absolutePath}", e)
        }
    }

    private fun configureRootfs(rootfsDir: File, distro: String) {
        val etcDir = File(rootfsDir, "etc").apply { mkdirs() }
        // 某些 rootfs 自带指向 systemd-resolved 的断裂符号链接，先删再写普通文件
        val resolvConf = File(etcDir, "resolv.conf")
        deletePathEvenIfBrokenSymlink(resolvConf)
        resolvConf.writeText(
            "nameserver 8.8.8.8\nnameserver 1.1.1.1\nnameserver 223.5.5.5\n",
            StandardCharsets.UTF_8,
        )

        val hosts = File(etcDir, "hosts")
        if (!hosts.exists()) {
            hosts.writeText("127.0.0.1 localhost\n::1 localhost\n", StandardCharsets.UTF_8)
        }

        File(rootfsDir, "workspace").mkdirs()
        File(rootfsDir, "tmp").apply {
            mkdirs()
            setReadable(true, false)
            setWritable(true, false)
            setExecutable(true, false)
        }
        File(rootfsDir, "root").mkdirs()
        ensureSyntheticProc(rootfsDir)

        if (distro == "ubuntu") {
            // PRoot 环境下禁用 apt _apt 沙箱降权，避免 apt-get update 报权限错误
            val aptConfDir = File(rootfsDir, "etc/apt/apt.conf.d").apply { mkdirs() }
            File(aptConfDir, "99proot").writeText(
                "APT::Sandbox::User \"root\";\n",
                StandardCharsets.UTF_8,
            )
        }
    }

    private fun walkAndEnsureContainedDir(
        canonicalRootFile: File,
        segments: List<String>,
        label: String,
    ): File {
        val canonicalRoot = canonicalRootFile.canonicalPath
        var current = canonicalRootFile
        for (segment in segments) {
            current = File(current, segment)
            val typeBits = lstatTypeBits(current)
            when (typeBits) {
                S_IFLNK -> {
                    val resolved =
                        try {
                            current.canonicalFile
                        } catch (_: IOException) {
                            throw SecurityException("$label 包含断裂或不可解析的符号链接: $segment")
                        }
                    if (!isWithinCanonicalRoot(canonicalRoot, resolved.path) || !resolved.isDirectory) {
                        throw SecurityException("$label 包含越界或非目录符号链接: $segment")
                    }
                }
                S_IFDIR -> {
                    val resolved = current.canonicalPath
                    if (!isWithinCanonicalRoot(canonicalRoot, resolved)) {
                        throw SecurityException("$label 越出工作区根目录边界: $segment")
                    }
                }
                null -> {
                    if (!current.mkdir() && lstatTypeBits(current) != S_IFDIR) {
                        throw IOException("无法创建 $label 目录: ${current.absolutePath}")
                    }
                    val resolved = current.canonicalPath
                    if (!isWithinCanonicalRoot(canonicalRoot, resolved)) {
                        throw SecurityException("$label 越出工作区根目录边界: $segment")
                    }
                }
                else -> {
                    throw SecurityException("$label 路径包含非目录项: $segment")
                }
            }
        }
        return current.canonicalFile
    }

    private fun resolveContainedWorkspaceDir(workspaceDirOverride: String): File {
        val defaultDir = defaultWorkspaceDir()
        val canonicalBase = defaultDir.canonicalFile
        if (workspaceDirOverride.isBlank()) {
            return canonicalBase
        }
        if (workspaceDirOverride.indexOf('\u0000') >= 0) {
            throw SecurityException("workspaceDir 包含非法 NUL 字节")
        }
        val rawCandidate = workspaceDirOverride.trim().replace('\\', '/')
        val candidateFile = File(rawCandidate)
        val candidateAbs = candidateFile.absolutePath.trimEnd(File.separatorChar)
        val canonicalBasePath = canonicalBase.path.trimEnd(File.separatorChar)
        val rawBasePath = defaultDir.absolutePath.trimEnd(File.separatorChar)

        val relSuffix = when {
            candidateAbs == canonicalBasePath || candidateAbs == rawBasePath -> ""
            candidateAbs.startsWith("$canonicalBasePath${File.separator}") ->
                candidateAbs.substring(canonicalBasePath.length + 1)
            candidateAbs.startsWith("$rawBasePath${File.separator}") ->
                candidateAbs.substring(rawBasePath.length + 1)
            else -> throw SecurityException("workspaceDir 越出默认工作区根目录: $workspaceDirOverride")
        }
        if (relSuffix.isEmpty()) {
            return canonicalBase
        }
        val rawSegments = relSuffix.split(File.separatorChar, '/').filter { it.isNotEmpty() }
        if (rawSegments.any { it == ".." }) {
            throw SecurityException("workspaceDir 包含非法路径穿越片段 (..): $workspaceDirOverride")
        }
        val segments = rawSegments.filter { it != "." }
        return walkAndEnsureContainedDir(canonicalBase, segments, "workspaceDir")
    }

    private fun resolveContainedWorkingDir(
        workspaceDir: File,
        relativeWorkingDir: String,
    ): String {
        if (relativeWorkingDir.indexOf('\u0000') >= 0) {
            throw SecurityException("workingDir 包含非法 NUL 字节")
        }
        val normalized = relativeWorkingDir.trim().replace('\\', '/')
        if (normalized.isEmpty() || normalized == ".") {
            return ""
        }
        if (normalized.startsWith("/")) {
            throw SecurityException("workingDir 必须为工作区内的相对路径: $relativeWorkingDir")
        }
        val rawSegments = normalized.split('/').filter { it.isNotEmpty() }
        if (rawSegments.any { it == ".." }) {
            throw SecurityException("workingDir 包含非法路径穿越片段 (..): $relativeWorkingDir")
        }
        val segments = rawSegments.filter { it != "." }
        if (segments.isEmpty()) {
            return ""
        }
        walkAndEnsureContainedDir(workspaceDir, segments, "workingDir")
        return segments.joinToString("/")
    }

    private fun execSync(
        distro: String,
        command: String,
        relativeWorkingDir: String,
        workspaceDirOverride: String,
        timeoutMs: Long,
        execId: String,
        handle: ExecHandle,
    ): Map<String, Any?> {
        if (handle.cancelled.get()) {
            return mapOf(
                "exitCode" to -1,
                "stdout" to "",
                "stderr" to "",
                "timedOut" to false,
                "cancelled" to true,
                "durationMs" to 0L,
            )
        }
        if (isDistroBusy(distro)) {
            throw IllegalStateException("微型 Linux 环境 ($distro) 正在初始化或重置中，请稍候。")
        }

        val readLock = lockForDistro(distro).readLock()
        var holdsReadLock = false
        readLock.lock()
        holdsReadLock = true
        try {
            if (!isInstalled(distro) && rootfsSwapper.isValidRootfsDir(backupDirFor(distro))) {
                readLock.unlock()
                holdsReadLock = false
                tryRecoverPendingBackup(distro)
                readLock.lock()
                holdsReadLock = true
            }
            if (handle.cancelled.get()) {
                return mapOf(
                    "exitCode" to -1,
                    "stdout" to "",
                    "stderr" to "",
                    "timedOut" to false,
                    "cancelled" to true,
                    "durationMs" to 0L,
                )
            }
            if (isDistroBusy(distro)) {
                throw IllegalStateException("微型 Linux 环境 ($distro) 正在初始化或重置中，请稍候。")
            }

            val prootExec = prootExecFile()
            val prootLoader = prootLoaderFile()
            if (!prootExec.isFile || !prootLoader.isFile) {
                throw IllegalStateException("缺少 PRoot 原生运行组件，请重新安装包含 arm64-v8a/x86_64 原生库的 APK。")
            }
            val rootfsDir = rootfsDirFor(distro)
            if (!isInstalled(distro)) {
                throw IllegalStateException(
                    "安卓微型 Linux 环境（$distro）尚未初始化，请先在「设置 → 助手 → 运行与上下文」中点击初始化。",
                )
            }

            val workspaceDir = resolveContainedWorkspaceDir(workspaceDirOverride)
            val canonicalWorkspacePath = workspaceDir.canonicalPath
            if (canonicalWorkspacePath.indexOf(':') >= 0 || canonicalWorkspacePath.indexOf('\u0000') >= 0) {
                throw IllegalArgumentException("工作区路径包含 PRoot 挂载非法字符: $canonicalWorkspacePath")
            }

            val cleanRelDir = resolveContainedWorkingDir(workspaceDir, relativeWorkingDir)
            val containerWorkDir = if (cleanRelDir.isEmpty()) "/workspace" else "/workspace/$cleanRelDir"

            val safeRunDirName = execId.replace(Regex("[^A-Za-z0-9_.-]"), "_").take(48)
            val runTmpDir = File(prootTmpDir(), "run_${safeRunDirName}_${System.nanoTime()}").apply {
                mkdirs()
            }

            if (!File(rootfsDir, "proc/version").isFile) {
                ensureSyntheticProc(rootfsDir)
            }

            val args = mutableListOf(
                prootExec.absolutePath,
                "--kill-on-exit",
                "--link2symlink",
                "-0",
                "-r",
                rootfsDir.absolutePath,
                "-b",
                "/dev",
                "-b",
                "/sys",
                "-b",
                "$canonicalWorkspacePath:/workspace",
                "-w",
                containerWorkDir,
                "/usr/bin/env",
                "-i",
                "HOME=/root",
                "USER=root",
                "TERM=xterm-256color",
                "LANG=C.UTF-8",
                "LC_ALL=C.UTF-8",
                "DEBIAN_FRONTEND=noninteractive",
                "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
                "/bin/sh",
                "-c",
                command,
            )

            val pb = ProcessBuilder(args)
            pb.directory(workspaceDir)
            val env = pb.environment()
            env.clear()
            env["PROOT_LOADER"] = prootLoader.absolutePath
            env["PROOT_TMP_DIR"] = runTmpDir.absolutePath
            env["PROOT_NO_SECCOMP"] = "1"
            env["LD_LIBRARY_PATH"] = context.applicationInfo.nativeLibraryDir
            env["PATH"] = "/system/bin:/vendor/bin"

            val startMs = System.currentTimeMillis()
            if (handle.cancelled.get()) {
                if (runTmpDir.exists()) {
                    deleteRecursivelySafe(runTmpDir)
                }
                return mapOf(
                    "exitCode" to -1,
                    "stdout" to "",
                    "stderr" to "",
                    "timedOut" to false,
                    "cancelled" to true,
                    "durationMs" to 0L,
                )
            }

            val process = pb.start()
            handle.process = process
            if (handle.cancelled.get() || isDistroBusy(distro)) {
                handle.cancelled.set(true)
                destroyProcessCompat(process)
            }

            // 立即关闭子进程 stdin，避免等待交互输入导致命令卡死至超时
            try {
                process.outputStream.close()
            } catch (_: Exception) {
            }

            val stdoutBuffer = BoundedOutputBuffer(MAX_OUTPUT_BYTES)
            val stderrBuffer = BoundedOutputBuffer(MAX_OUTPUT_BYTES)

            val stdoutThread = Thread { readStreamBounded(process.inputStream, stdoutBuffer) }
            val stderrThread = Thread { readStreamBounded(process.errorStream, stderrBuffer) }
            stdoutThread.start()
            stderrThread.start()

            try {
                val finished = waitForProcessCompat(process, timeoutMs, TimeUnit.MILLISECONDS)
                if (!finished) {
                    destroyProcessCompat(process)
                    waitForProcessCompat(process, 2, TimeUnit.SECONDS)
                }
                stdoutThread.join(2_000)
                stderrThread.join(2_000)

                val durationMs = System.currentTimeMillis() - startMs
                val wasCancelled = handle.cancelled.get()
                val timedOut = !finished && !wasCancelled
                val exitCode = when {
                    wasCancelled -> -1
                    finished -> process.exitValue()
                    else -> -1
                }
                return mapOf(
                    "exitCode" to exitCode,
                    "stdout" to stdoutBuffer.toUtf8String(),
                    "stderr" to stderrBuffer.toUtf8String(),
                    "timedOut" to timedOut,
                    "cancelled" to wasCancelled,
                    "durationMs" to durationMs,
                )
            } finally {
                activeExecs.remove(execId, handle)
                if (isProcessAliveCompat(process)) {
                    destroyProcessCompat(process)
                }
                try {
                    process.inputStream.close()
                } catch (_: Exception) {
                }
                try {
                    process.errorStream.close()
                } catch (_: Exception) {
                }
                if (stdoutThread.isAlive) {
                    stdoutThread.interrupt()
                }
                if (stderrThread.isAlive) {
                    stderrThread.interrupt()
                }
                if (runTmpDir.exists()) {
                    deleteRecursivelySafe(runTmpDir)
                }
            }
        } finally {
            if (holdsReadLock) {
                readLock.unlock()
            }
        }
    }

    private fun readStreamBounded(input: InputStream, output: BoundedOutputBuffer) {
        try {
            val buf = ByteArray(8192)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                output.write(buf, 0, n)
            }
        } catch (_: Exception) {
            // 进程被超时终止时流关闭属预期行为
        } finally {
            try {
                input.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun downloadFile(urlString: String, target: File, expectedSha256: String) {
        val normalizedExpected = expectedSha256.trim().lowercase()
        if (!SHA256_HEX_REGEX.matches(normalizedExpected)) {
            throw IllegalArgumentException("无效的 SHA-256 校验值")
        }

        var currentUrl = urlString.trim()
        var redirects = 0
        while (redirects < 6) {
            val parsedUrl = URL(currentUrl)
            if (!parsedUrl.protocol.equals("https", ignoreCase = true)) {
                throw SecurityException("拒绝非 HTTPS rootfs 下载地址: $currentUrl")
            }
            val rawConn = parsedUrl.openConnection()
            if (rawConn !is HttpsURLConnection) {
                throw SecurityException("rootfs 下载连接必须使用 HTTPS: $currentUrl")
            }
            val conn = rawConn.apply {
                connectTimeout = 20_000
                readTimeout = 120_000
                instanceFollowRedirects = false
                setRequestProperty("User-Agent", "NovelAI-Harness-Android")
            }
            try {
                val code = conn.responseCode
                if (code in 300..399) {
                    val location = conn.getHeaderField("Location")
                        ?: throw IllegalStateException("下载重定向缺少 Location 头 (HTTP $code)")
                    val nextUrl = URL(parsedUrl, location)
                    if (!nextUrl.protocol.equals("https", ignoreCase = true)) {
                        throw SecurityException("拒绝降级至非 HTTPS 的重定向目标: $nextUrl")
                    }
                    currentUrl = nextUrl.toString()
                    redirects++
                    continue
                }
                if (code !in 200..299) {
                    throw IllegalStateException("下载 Linux rootfs 失败 (HTTP $code): $currentUrl")
                }

                val expectedLength =
                    conn.getHeaderField("Content-Length")?.trim()?.toLongOrNull() ?: -1L
                val digest = MessageDigest.getInstance("SHA-256")
                var totalBytes = 0L

                BufferedInputStream(conn.inputStream).use { input ->
                    FileOutputStream(target).use { output ->
                        val buf = ByteArray(32 * 1024)
                        while (true) {
                            val read = input.read(buf)
                            if (read < 0) break
                            output.write(buf, 0, read)
                            digest.update(buf, 0, read)
                            totalBytes += read
                        }
                    }
                }

                if (expectedLength >= 0L && totalBytes != expectedLength) {
                    target.delete()
                    throw IOException(
                        "rootfs 下载长度不匹配: 预期 $expectedLength 字节，实际 $totalBytes 字节",
                    )
                }

                val actualSha256 = digest.digest().joinToString("") { "%02x".format(it) }
                if (!actualSha256.equals(normalizedExpected, ignoreCase = true)) {
                    target.delete()
                    throw SecurityException(
                        "rootfs SHA-256 校验失败: 预期 $normalizedExpected，实际 $actualSha256",
                    )
                }
                return
            } finally {
                conn.disconnect()
            }
        }
        throw IllegalStateException("下载 Linux rootfs 重定向次数过多")
    }

    private fun isWithinCanonicalRoot(canonicalRoot: String, candidateCanonical: String): Boolean =
        candidateCanonical == canonicalRoot ||
            candidateCanonical.startsWith("$canonicalRoot${File.separator}")

    private fun validateRelativeTarPath(rawPath: String, kind: String): List<String> {
        if (rawPath.indexOf('\u0000') >= 0) {
            throw SecurityException("TAR $kind 包含非法 NUL 字节")
        }
        val normalized = rawPath.replace('\\', '/').removePrefix("./").trimStart('/')
        if (normalized.isEmpty() || normalized == ".") {
            return emptyList()
        }
        val segments = normalized.split('/').filter { it.isNotEmpty() && it != "." }
        if (segments.any { it == ".." }) {
            throw SecurityException("TAR $kind 包含非法路径穿越片段 (..): $rawPath")
        }
        return segments
    }

    private fun resolveSafeTarOutputFile(
        destDir: File,
        canonicalDest: String,
        segments: List<String>,
        createParents: Boolean,
    ): File {
        var current = destDir
        val parentSegments = if (segments.size > 1) segments.subList(0, segments.size - 1) else emptyList()
        for (segment in parentSegments) {
            current = File(current, segment)
            val existingType = lstatTypeBits(current)
            if (existingType != null) {
                val resolved = current.canonicalPath
                if (!isWithinCanonicalRoot(canonicalDest, resolved)) {
                    throw SecurityException("TAR 条目父路径越出解压根目录: ${segments.joinToString("/")}")
                }
            } else if (createParents) {
                if (!current.mkdir() && !current.isDirectory) {
                    throw IOException("无法创建 TAR 解压父目录: ${current.absolutePath}")
                }
                val resolved = current.canonicalPath
                if (!isWithinCanonicalRoot(canonicalDest, resolved)) {
                    throw SecurityException("TAR 条目父路径越出解压根目录: ${segments.joinToString("/")}")
                }
            }
        }

        val outFile = File(current, segments.last())
        val parentCanonical = (outFile.parentFile ?: destDir).canonicalPath
        if (!isWithinCanonicalRoot(canonicalDest, parentCanonical)) {
            throw SecurityException("TAR 条目父目录越出解压根目录: ${segments.joinToString("/")}")
        }
        // 若目标已存在且不是符号链接，也校验其真实路径未越界
        val outType = lstatTypeBits(outFile)
        if (outType != null && outType != S_IFLNK) {
            val outCanonical = outFile.canonicalPath
            if (!isWithinCanonicalRoot(canonicalDest, outCanonical)) {
                throw SecurityException("TAR 条目目标路径越出解压根目录: ${segments.joinToString("/")}")
            }
        }
        return outFile
    }

    /**
     * 纯 Kotlin 流式 TAR.GZ 解压器（支持 USTAR、GNU LongName/LongLink、PAX 扩展头、
     * 符号链接、硬链接及可执行权限位），避免依赖各厂商裁剪的 toybox tar 行为差异。
     */
    private fun extractTarGz(archive: File, destDir: File) {
        val canonicalDest = destDir.canonicalPath
        val header = ByteArray(512)
        var gnuLongName: String? = null
        var gnuLongLink: String? = null
        var paxPath: String? = null
        var paxLinkPath: String? = null
        var paxSize: Long? = null
        var sawZeroBlock = false

        GZIPInputStream(BufferedInputStream(FileInputStream(archive))).use { tar ->
            while (true) {
                val readHeader = readFully(tar, header, 0, 512)
                if (readHeader == 0) {
                    throw EOFException("TAR 归档意外提前结束（缺少全零结束块）")
                }
                if (readHeader < 512) {
                    throw EOFException("TAR 文件头不完整（仅读取 $readHeader / 512 字节）")
                }
                if (isAllZero(header)) {
                    sawZeroBlock = true
                    break
                }

                val typeFlag = header[156].toInt().toChar()
                val rawName = readTarString(header, 0, 100)
                val prefix = readTarString(header, 345, 155)
                val baseName = if (prefix.isNotEmpty()) "$prefix/$rawName" else rawName
                val rawLinkName = readTarString(header, 157, 100)
                val mode = parseOctal(header, 100, 8)
                val rawSize = parseTarSize(header, 124, 12)
                val entrySize = paxSize ?: rawSize
                if (entrySize < 0L) {
                    throw IOException("TAR 条目大小非法: $entrySize")
                }

                if (typeFlag == 'L' || typeFlag == 'K') {
                    val data = readExactBytes(tar, entrySize)
                    skipTarPadding(tar, entrySize)
                    val text = String(data, StandardCharsets.UTF_8).trimEnd('\u0000')
                    if (typeFlag == 'L') gnuLongName = text else gnuLongLink = text
                    continue
                }
                if (typeFlag == 'x' || typeFlag == 'g') {
                    val data = readExactBytes(tar, entrySize)
                    skipTarPadding(tar, entrySize)
                    if (typeFlag == 'x') {
                        val pax = parsePaxHeaders(String(data, StandardCharsets.UTF_8))
                        paxPath = pax["path"]
                        paxLinkPath = pax["linkpath"]
                        paxSize = pax["size"]?.toLongOrNull()
                    }
                    continue
                }

                val rawEntryPath = paxPath ?: gnuLongName ?: baseName
                val linkTarget = paxLinkPath ?: gnuLongLink ?: rawLinkName
                gnuLongName = null
                gnuLongLink = null
                paxPath = null
                paxLinkPath = null
                paxSize = null

                val segments = validateRelativeTarPath(rawEntryPath, "条目路径")
                if (segments.isEmpty()) {
                    skipBytes(tar, entrySize)
                    skipTarPadding(tar, entrySize)
                    continue
                }

                val outFile = resolveSafeTarOutputFile(
                    destDir = destDir,
                    canonicalDest = canonicalDest,
                    segments = segments,
                    createParents = true,
                )

                when (typeFlag) {
                    '5' -> {
                        if (lstatTypeBits(outFile) == S_IFLNK) {
                            throw SecurityException("拒绝将 TAR 目录解压至已有符号链接: $rawEntryPath")
                        }
                        if (!outFile.exists() && !outFile.mkdirs()) {
                            throw IOException("无法创建 TAR 目录: ${outFile.absolutePath}")
                        }
                        if (!isWithinCanonicalRoot(canonicalDest, outFile.canonicalPath)) {
                            throw SecurityException("TAR 目录越出解压根目录: $rawEntryPath")
                        }
                        applyPermissions(outFile, mode, isDirectory = true)
                    }
                    '2' -> {
                        if (linkTarget.indexOf('\u0000') >= 0) {
                            throw SecurityException("TAR 符号链接目标包含非法 NUL 字节")
                        }
                        deletePathEvenIfBrokenSymlink(outFile)
                        Os.symlink(linkTarget, outFile.absolutePath)
                    }
                    '1' -> {
                        val targetSegments = validateRelativeTarPath(linkTarget, "硬链接目标")
                        if (targetSegments.isEmpty()) {
                            throw SecurityException("TAR 硬链接目标不能为空: $rawEntryPath")
                        }
                        val targetFile = resolveSafeTarOutputFile(
                            destDir = destDir,
                            canonicalDest = canonicalDest,
                            segments = targetSegments,
                            createParents = false,
                        )
                        val targetType = lstatTypeBits(targetFile)
                        if (targetType != S_IFREG) {
                            throw SecurityException("TAR 硬链接目标必须为解压目录内的普通文件: $linkTarget")
                        }
                        val targetCanonical = targetFile.canonicalPath
                        if (!isWithinCanonicalRoot(canonicalDest, targetCanonical)) {
                            throw SecurityException("TAR 硬链接目标越出解压根目录: $linkTarget")
                        }
                        deletePathEvenIfBrokenSymlink(outFile)
                        try {
                            Os.link(targetFile.absolutePath, outFile.absolutePath)
                        } catch (_: Exception) {
                            targetFile.copyTo(outFile, overwrite = true)
                            applyPermissions(outFile, mode)
                        }
                    }
                    '0', '\u0000' -> {
                        deletePathEvenIfBrokenSymlink(outFile)
                        FileOutputStream(outFile).use { out ->
                            copyExactBytes(tar, out, entrySize)
                        }
                        skipTarPadding(tar, entrySize)
                        applyPermissions(outFile, mode)
                        continue
                    }
                    else -> {
                        // 忽略设备节点 / FIFO 等非普通条目
                    }
                }

                if (entrySize > 0) {
                    skipBytes(tar, entrySize)
                    skipTarPadding(tar, entrySize)
                }
            }

            if (!sawZeroBlock) {
                throw EOFException("TAR 归档缺少全零结束块")
            }
            // 排空剩余 GZIP 流以强制校验 GZIP 尾部 CRC32 与 ISIZE
            val drainBuf = ByteArray(4096)
            while (tar.read(drainBuf) >= 0) {
                // drain to EOF
            }
        }
    }

    private fun applyPermissions(file: File, mode: Long, isDirectory: Boolean = false) {
        val rawMode = (mode and 0x1FF).toInt()
        val effectiveMode = if (isDirectory) rawMode or 0x1C0 else rawMode
        try {
            Os.chmod(file.absolutePath, effectiveMode)
        } catch (_: Exception) {
            if (isDirectory || (mode and 0b001001001L) != 0L) {
                file.setExecutable(true, false)
            }
        }
    }

    private fun parsePaxHeaders(content: String): Map<String, String> {
        val map = mutableMapOf<String, String>()
        var idx = 0
        while (idx < content.length) {
            val space = content.indexOf(' ', idx)
            if (space <= idx) break
            val recordLen = content.substring(idx, space).toIntOrNull() ?: break
            val end = (idx + recordLen).coerceAtMost(content.length)
            val record = content.substring(space + 1, end).trimEnd('\n')
            val eq = record.indexOf('=')
            if (eq > 0) {
                map[record.substring(0, eq)] = record.substring(eq + 1)
            }
            idx = if (end > idx) end else break
        }
        return map
    }

    private fun readTarString(buf: ByteArray, offset: Int, length: Int): String {
        var end = offset
        val limit = offset + length
        while (end < limit && buf[end].toInt() != 0) {
            end++
        }
        return String(buf, offset, end - offset, StandardCharsets.UTF_8)
    }

    private fun parseOctal(buf: ByteArray, offset: Int, length: Int): Long {
        var result = 0L
        var i = offset
        val end = offset + length
        while (i < end && (buf[i] == ' '.code.toByte() || buf[i].toInt() == 0)) i++
        while (i < end && buf[i] >= '0'.code.toByte() && buf[i] <= '7'.code.toByte()) {
            result = (result shl 3) + (buf[i] - '0'.code.toByte())
            i++
        }
        return result
    }

    private fun parseTarSize(buf: ByteArray, offset: Int, length: Int): Long {
        if ((buf[offset].toInt() and 0x80) != 0) {
            var result = 0L
            for (i in offset + 1 until offset + length) {
                result = (result shl 8) or (buf[i].toLong() and 0xFFL)
            }
            return result
        }
        return parseOctal(buf, offset, length)
    }

    private fun isAllZero(buf: ByteArray): Boolean {
        for (b in buf) {
            if (b.toInt() != 0) return false
        }
        return true
    }

    private fun readFully(input: InputStream, buf: ByteArray, offset: Int, length: Int): Int {
        var total = 0
        while (total < length) {
            val n = input.read(buf, offset + total, length - total)
            if (n < 0) break
            total += n
        }
        return total
    }

    private fun readExactBytes(input: InputStream, length: Long): ByteArray {
        if (length < 0L || length > Int.MAX_VALUE.toLong()) {
            throw IOException("TAR 扩展数据块长度非法: $length")
        }
        val len = length.toInt()
        val out = ByteArray(len)
        val read = readFully(input, out, 0, len)
        if (read < len) {
            throw EOFException("TAR 扩展数据块被截断（仅读取 $read / $len 字节）")
        }
        return out
    }

    private fun copyExactBytes(input: InputStream, output: FileOutputStream, length: Long) {
        val buf = ByteArray(16 * 1024)
        var remaining = length
        while (remaining > 0) {
            val toRead = minOf(buf.size.toLong(), remaining).toInt()
            val n = input.read(buf, 0, toRead)
            if (n < 0) {
                throw EOFException("TAR 文件内容被截断（剩余 $remaining 字节未读取）")
            }
            output.write(buf, 0, n)
            remaining -= n
        }
    }

    private fun skipBytes(input: InputStream, length: Long) {
        var remaining = length
        val buf = ByteArray(4096)
        while (remaining > 0) {
            val n = input.read(buf, 0, minOf(buf.size.toLong(), remaining).toInt())
            if (n < 0) {
                throw EOFException("TAR 跳过数据块时遇到意外 EOF（剩余 $remaining 字节）")
            }
            remaining -= n
        }
    }

    private fun skipTarPadding(input: InputStream, size: Long) {
        val rem = size % 512L
        if (rem != 0L) {
            skipBytes(input, 512L - rem)
        }
    }

    private fun deletePathEvenIfBrokenSymlink(file: File): Boolean {
        return try {
            Os.remove(file.absolutePath)
            true
        } catch (_: Exception) {
            if (lstatTypeBits(file) == null) {
                true
            } else {
                file.delete() || lstatTypeBits(file) == null
            }
        }
    }

    private fun deleteRecursivelySafe(root: File): Boolean =
        rootfsSwapper.deleteRecursivelySafe(root)

    private fun computeDirectorySize(root: File): Long {
        var total = 0L
        val stack = ArrayDeque<File>()
        stack.add(root)
        while (stack.isNotEmpty()) {
            val current = stack.removeLast()
            val stat = try {
                Os.lstat(current.absolutePath)
            } catch (_: Exception) {
                continue
            }
            val typeBits = stat.st_mode and S_IFMT
            if (typeBits == S_IFLNK) continue
            if (typeBits == S_IFDIR) {
                current.listFiles()?.forEach { stack.add(it) }
            } else if (typeBits == S_IFREG) {
                total += stat.st_size
            }
        }
        return total
    }
}
