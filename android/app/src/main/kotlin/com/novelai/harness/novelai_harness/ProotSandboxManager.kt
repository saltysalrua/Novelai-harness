package com.novelai.harness.novelai_harness

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.system.Os
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.charset.StandardCharsets
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.zip.GZIPInputStream

/**
 * Android 无 Root 微型 Linux 沙箱管理器（PRoot + Ubuntu Base / Alpine rootfs）。
 *
 * - 利用 `jniLibs/<abi>/libproot_exec.so` 与 `libproot_loader.so`（随 `useLegacyPackaging = true`
 *   解压至可执行 `nativeLibraryDir`），配合 `PROOT_LOADER` 绕过 Android 10+ W^X 限制；
 * - 按需下载官方 rootfs（Ubuntu Base 24.04 或 Alpine 3.21）至应用私有目录并完整保留符号链接与可执行位；
 * - 绑定挂载统一工作区目录至容器内 `/workspace`，供 Agent 与桌面端共用同一套 Shell + 文件工具协议。
 */
class ProotSandboxManager(private val context: Context) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newCachedThreadPool()

    companion object {
        const val CHANNEL_NAME = "novelai_harness/proot_workspace"
        private const val MAX_OUTPUT_BYTES = 256 * 1024
        private const val READY_MARKER = ".novelai_rootfs_ready"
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
                ioExecutor.execute {
                    try {
                        setupRootfsSync(distro, customUrl)
                        postSuccess(result, buildStatusMap(distro))
                    } catch (e: Exception) {
                        postError(result, "SETUP_FAILED", e.message ?: "初始化微型 Linux 环境失败")
                    }
                }
            }
            "resetRootfs" -> {
                val distro = normalizeDistro(call.argument<String>("distro"))
                ioExecutor.execute {
                    try {
                        val rootfsDir = rootfsDirFor(distro)
                        if (rootfsDir.exists()) {
                            deleteRecursivelySafe(rootfsDir)
                        }
                        postSuccess(result, buildStatusMap(distro))
                    } catch (e: Exception) {
                        postError(result, "RESET_FAILED", e.message ?: "清理微型 Linux 环境失败")
                    }
                }
            }
            "exec" -> {
                val distro = normalizeDistro(call.argument<String>("distro"))
                val command = call.argument<String>("command").orEmpty()
                val workingDir = call.argument<String>("workingDir").orEmpty()
                val workspaceDirPath = call.argument<String>("workspaceDir").orEmpty()
                val timeoutMs = (call.argument<Number>("timeoutMs")?.toLong() ?: 60_000L)
                    .coerceIn(1_000L, 300_000L)
                if (command.isBlank()) {
                    result.error("INVALID_ARGS", "command 不能为空", null)
                    return
                }
                ioExecutor.execute {
                    try {
                        val execResult = execSync(
                            distro = distro,
                            command = command,
                            relativeWorkingDir = workingDir,
                            workspaceDirOverride = workspaceDirPath,
                            timeoutMs = timeoutMs,
                        )
                        postSuccess(result, execResult)
                    } catch (e: Exception) {
                        postError(result, "EXEC_FAILED", e.message ?: "执行 Linux 命令失败")
                    }
                }
            }
            else -> result.notImplemented()
        }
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

    private fun isInstalled(distro: String): Boolean {
        val dir = rootfsDirFor(distro)
        return File(dir, READY_MARKER).isFile &&
            (File(dir, "bin/sh").exists() || File(dir, "usr/bin/sh").exists())
    }

    private fun buildStatusMap(distro: String): Map<String, Any?> {
        val abi = detectSupportedAbi()
        val hasBinaries = prootExecFile().isFile && prootLoaderFile().isFile
        val installed = isInstalled(distro)
        val rootfsDir = rootfsDirFor(distro)
        val workspaceDir = defaultWorkspaceDir()
        val sizeBytes = if (installed) computeDirectorySize(rootfsDir) else 0L
        return mapOf(
            "supported" to (abi != null && hasBinaries),
            "abi" to (abi ?: Build.SUPPORTED_ABIS.firstOrNull().orEmpty()),
            "hasProotBinaries" to hasBinaries,
            "distro" to distro,
            "installed" to installed,
            "rootfsDir" to rootfsDir.absolutePath,
            "workspaceDir" to workspaceDir.absolutePath,
            "rootfsSizeBytes" to sizeBytes,
        )
    }

    private fun resolveDownloadUrl(distro: String, abi: String, customUrl: String): String {
        if (customUrl.isNotEmpty()) {
            return customUrl
        }
        return when (distro) {
            "alpine" -> when (abi) {
                "arm64-v8a" -> "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/aarch64/alpine-minirootfs-3.21.3-aarch64.tar.gz"
                "x86_64" -> "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/x86_64/alpine-minirootfs-3.21.3-x86_64.tar.gz"
                else -> throw IllegalStateException("不支持的设备架构: $abi")
            }
            else -> when (abi) {
                "arm64-v8a" -> "https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/ubuntu-base-24.04.5-base-arm64.tar.gz"
                "x86_64" -> "https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/ubuntu-base-24.04.5-base-amd64.tar.gz"
                else -> throw IllegalStateException("不支持的设备架构: $abi")
            }
        }
    }

    private fun setupRootfsSync(distro: String, customUrl: String) {
        val abi = detectSupportedAbi()
            ?: throw IllegalStateException("当前设备架构不受支持（仅支持 arm64-v8a / x86_64）。")
        if (!prootExecFile().isFile || !prootLoaderFile().isFile) {
            throw IllegalStateException("缺少 PRoot 原生运行组件（libproot_exec.so / libproot_loader.so）。")
        }

        val url = resolveDownloadUrl(distro, abi, customUrl)
        val tmpArchive = File(context.cacheDir, "rootfs_${distro}_${System.currentTimeMillis()}.tar.gz")
        val stagingDir = File(rootfsBaseDir(), "${distro}_staging_${System.currentTimeMillis()}")
        val finalDir = rootfsDirFor(distro)

        try {
            downloadFile(url, tmpArchive)
            stagingDir.mkdirs()
            extractTarGz(tmpArchive, stagingDir)
            configureRootfs(stagingDir, distro)
            File(stagingDir, READY_MARKER).writeText("distro=$distro\nabi=$abi\n")

            if (finalDir.exists()) {
                deleteRecursivelySafe(finalDir)
            }
            finalDir.parentFile?.mkdirs()
            if (!stagingDir.renameTo(finalDir)) {
                throw IllegalStateException("无法激活已解压的 Linux rootfs 目录")
            }
        } catch (e: Exception) {
            if (stagingDir.exists()) {
                deleteRecursivelySafe(stagingDir)
            }
            throw e
        } finally {
            tmpArchive.delete()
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

        if (distro == "ubuntu") {
            // PRoot 环境下禁用 apt _apt 沙箱降权，避免 apt-get update 报权限错误
            val aptConfDir = File(rootfsDir, "etc/apt/apt.conf.d").apply { mkdirs() }
            File(aptConfDir, "99proot").writeText(
                "APT::Sandbox::User \"root\";\n",
                StandardCharsets.UTF_8,
            )
        }
    }

    private fun execSync(
        distro: String,
        command: String,
        relativeWorkingDir: String,
        workspaceDirOverride: String,
        timeoutMs: Long,
    ): Map<String, Any?> {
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

        val workspaceDir = if (workspaceDirOverride.isNotBlank()) {
            File(workspaceDirOverride).apply { mkdirs() }
        } else {
            defaultWorkspaceDir()
        }

        val cleanRelDir = relativeWorkingDir
            .replace('\\', '/')
            .trim('/')
            .split('/')
            .filter { it.isNotEmpty() && it != "." && it != ".." }
            .joinToString("/")
        val containerWorkDir = if (cleanRelDir.isEmpty()) "/workspace" else "/workspace/$cleanRelDir"
        if (cleanRelDir.isNotEmpty()) {
            File(workspaceDir, cleanRelDir).mkdirs()
        }

        val args = mutableListOf(
            prootExec.absolutePath,
            "--link2symlink",
            "-0",
            "-r",
            rootfsDir.absolutePath,
            "-b",
            "/dev",
            "-b",
            "/proc",
            "-b",
            "/sys",
            "-b",
            "${workspaceDir.absolutePath}:/workspace",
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
        env["PROOT_LOADER"] = prootLoader.absolutePath
        env["PROOT_TMP_DIR"] = prootTmpDir().absolutePath
        env["PROOT_NO_SECCOMP"] = "1"
        env["LD_LIBRARY_PATH"] = context.applicationInfo.nativeLibraryDir

        val startMs = System.currentTimeMillis()
        val process = pb.start()
        val stdoutBuffer = ByteArrayOutputStream()
        val stderrBuffer = ByteArrayOutputStream()

        val stdoutThread = Thread { readStreamBounded(process.inputStream, stdoutBuffer, MAX_OUTPUT_BYTES) }
        val stderrThread = Thread { readStreamBounded(process.errorStream, stderrBuffer, MAX_OUTPUT_BYTES) }
        stdoutThread.start()
        stderrThread.start()

        val finished = process.waitFor(timeoutMs, TimeUnit.MILLISECONDS)
        if (!finished) {
            process.destroyForcibly()
            process.waitFor(2, TimeUnit.SECONDS)
        }
        stdoutThread.join(2_000)
        stderrThread.join(2_000)

        val durationMs = System.currentTimeMillis() - startMs
        val exitCode = if (finished) process.exitValue() else -1
        return mapOf(
            "exitCode" to exitCode,
            "stdout" to stdoutBuffer.toString(StandardCharsets.UTF_8.name()),
            "stderr" to stderrBuffer.toString(StandardCharsets.UTF_8.name()),
            "timedOut" to !finished,
            "durationMs" to durationMs,
        )
    }

    private fun readStreamBounded(input: InputStream, output: ByteArrayOutputStream, maxBytes: Int) {
        try {
            val buf = ByteArray(8192)
            var total = 0
            var truncated = false
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                val remaining = maxBytes - total
                if (remaining > 0) {
                    val toWrite = minOf(n, remaining)
                    output.write(buf, 0, toWrite)
                    total += toWrite
                } else if (!truncated) {
                    truncated = true
                    output.write("\n...[输出已截断]...\n".toByteArray(StandardCharsets.UTF_8))
                }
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

    private fun downloadFile(urlString: String, target: File) {
        var currentUrl = urlString
        var redirects = 0
        while (redirects < 6) {
            val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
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
                    currentUrl = URL(URL(currentUrl), location).toString()
                    redirects++
                    continue
                }
                if (code !in 200..299) {
                    throw IllegalStateException("下载 Linux rootfs 失败 (HTTP $code): $currentUrl")
                }
                BufferedInputStream(conn.inputStream).use { input ->
                    FileOutputStream(target).use { output ->
                        val buf = ByteArray(32 * 1024)
                        while (true) {
                            val read = input.read(buf)
                            if (read < 0) break
                            output.write(buf, 0, read)
                        }
                    }
                }
                return
            } finally {
                conn.disconnect()
            }
        }
        throw IllegalStateException("下载 Linux rootfs 重定向次数过多")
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

        GZIPInputStream(BufferedInputStream(FileInputStream(archive))).use { tar ->
            while (true) {
                val readHeader = readFully(tar, header, 0, 512)
                if (readHeader < 512 || isAllZero(header)) {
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

                val entryPath = (paxPath ?: gnuLongName ?: baseName).removePrefix("./").trimStart('/')
                val linkTarget = paxLinkPath ?: gnuLongLink ?: rawLinkName
                gnuLongName = null
                gnuLongLink = null
                paxPath = null
                paxLinkPath = null
                paxSize = null

                if (entryPath.isEmpty() || entryPath == ".") {
                    skipBytes(tar, entrySize)
                    skipTarPadding(tar, entrySize)
                    continue
                }

                val outFile = File(destDir, entryPath)
                val parentCanonical = (outFile.parentFile ?: destDir).apply { mkdirs() }.canonicalPath
                if (parentCanonical != canonicalDest &&
                    !parentCanonical.startsWith("$canonicalDest${File.separator}")
                ) {
                    skipBytes(tar, entrySize)
                    skipTarPadding(tar, entrySize)
                    continue
                }

                when (typeFlag) {
                    '5' -> {
                        outFile.mkdirs()
                        applyPermissions(outFile, mode)
                    }
                    '2' -> {
                        deletePathEvenIfBrokenSymlink(outFile)
                        Os.symlink(linkTarget, outFile.absolutePath)
                    }
                    '1' -> {
                        val normalizedTarget = linkTarget.removePrefix("./").trimStart('/')
                        val targetFile = File(destDir, normalizedTarget)
                        deletePathEvenIfBrokenSymlink(outFile)
                        try {
                            Os.link(targetFile.absolutePath, outFile.absolutePath)
                        } catch (_: Exception) {
                            if (targetFile.isFile) {
                                targetFile.copyTo(outFile, overwrite = true)
                                applyPermissions(outFile, mode)
                            }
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
        }
    }

    private fun applyPermissions(file: File, mode: Long) {
        try {
            Os.chmod(file.absolutePath, (mode and 0x1FF).toInt())
        } catch (_: Exception) {
            if ((mode and 0b001001001L) != 0L) {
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
        val len = length.toInt().coerceAtLeast(0)
        val out = ByteArray(len)
        readFully(input, out, 0, len)
        return out
    }

    private fun copyExactBytes(input: InputStream, output: FileOutputStream, length: Long) {
        val buf = ByteArray(16 * 1024)
        var remaining = length
        while (remaining > 0) {
            val toRead = minOf(buf.size.toLong(), remaining).toInt()
            val n = input.read(buf, 0, toRead)
            if (n < 0) break
            output.write(buf, 0, n)
            remaining -= n
        }
    }

    private fun skipBytes(input: InputStream, length: Long) {
        var remaining = length
        val buf = ByteArray(4096)
        while (remaining > 0) {
            val n = input.read(buf, 0, minOf(buf.size.toLong(), remaining).toInt())
            if (n < 0) break
            remaining -= n
        }
    }

    private fun skipTarPadding(input: InputStream, size: Long) {
        val rem = size % 512L
        if (rem != 0L) {
            skipBytes(input, 512L - rem)
        }
    }

    private fun deletePathEvenIfBrokenSymlink(file: File) {
        try {
            Os.remove(file.absolutePath)
        } catch (_: Exception) {
            file.delete()
        }
    }

    private fun deleteRecursivelySafe(root: File) {
        try {
            val stat = Os.lstat(root.absolutePath)
            val isSymlink = (stat.st_mode and 0xF000) == 0xA000
            if (isSymlink) {
                Os.remove(root.absolutePath)
                return
            }
        } catch (_: Exception) {
            return
        }
        if (root.isDirectory) {
            root.listFiles()?.forEach { child -> deleteRecursivelySafe(child) }
        }
        deletePathEvenIfBrokenSymlink(root)
    }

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
            val typeBits = stat.st_mode and 0xF000
            if (typeBits == 0xA000) continue
            if (typeBits == 0x4000) {
                current.listFiles()?.forEach { stack.add(it) }
            } else if (typeBits == 0x8000) {
                total += stat.st_size
            }
        }
        return total
    }
}
