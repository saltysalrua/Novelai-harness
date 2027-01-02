package com.novelai.harness.novelai_harness

import java.io.File
import java.io.FileNotFoundException
import java.io.IOException

internal data class WorkspaceStatInfo(
    val mode: Int,
    val dev: Long,
    val ino: Long,
) {
    val typeBits: Int get() = mode and WorkspaceFileOperations.S_IFMT
}

internal interface WorkspaceFsOps {
    fun lstatOrNull(file: File): WorkspaceStatInfo?
    fun chmod(file: File, mode: Int)
    fun removeNoFollow(file: File): Boolean
    fun listFiles(dir: File): Array<File>?
    fun rename(source: File, target: File): Boolean
    fun logWarn(message: String, error: Throwable? = null)
}

internal class WorkspaceFileOperations(
    private val ops: WorkspaceFsOps,
) {
    companion object {
        const val S_IFMT = 0xF000
        const val S_IFREG = 0x8000
        const val S_IFDIR = 0x4000
        const val S_IFLNK = 0xA000
    }

    fun lstatTypeBits(file: File): Int? = ops.lstatOrNull(file)?.typeBits

    fun entryExistsNoFollow(file: File): Boolean = lstatTypeBits(file) != null

    fun isSymlink(file: File): Boolean = lstatTypeBits(file) == S_IFLNK

    fun isRealDirectory(file: File): Boolean = lstatTypeBits(file) == S_IFDIR

    fun isWithinCanonicalRoot(root: File, candidate: File): Boolean {
        val canonical =
            try {
                candidate.canonicalFile
            } catch (_: IOException) {
                return false
            }
        return canonical.path == root.path ||
            canonical.path.startsWith("${root.path}${File.separator}")
    }

    fun deleteRecursivelySafe(root: File, file: File): Boolean {
        val typeBits = lstatTypeBits(file) ?: return true
        if (typeBits == S_IFLNK) {
            return ops.removeNoFollow(file) && !entryExistsNoFollow(file)
        }
        if (typeBits == S_IFDIR) {
            val canonical =
                try {
                    file.canonicalFile
                } catch (e: IOException) {
                    ops.logWarn("Failed to canonicalize directory before delete: ${file.absolutePath}", e)
                    return false
                }
            if (canonical.path == root.path ||
                !canonical.path.startsWith("${root.path}${File.separator}")
            ) {
                return false
            }
            try {
                ops.chmod(file, 0x1C0)
            } catch (e: Exception) {
                ops.logWarn("Failed to chmod 0700 directory before delete: ${file.absolutePath}", e)
            }
            val children = ops.listFiles(file) ?: return false
            for (child in children) {
                if (!deleteRecursivelySafe(root, child)) {
                    return false
                }
            }
        }
        return ops.removeNoFollow(file) && !entryExistsNoFollow(file)
    }

    fun copyEntry(root: File, source: File, target: File) {
        try {
            copyRecursive(root, source, target, mutableSetOf())
        } catch (e: Exception) {
            cleanupPartialTarget(root, target, e)
            if (e is FileNotFoundException) {
                throw e
            }
            throw FileNotFoundException("Failed to copy ${source.name}: ${e.message}").apply {
                initCause(e)
            }
        }
    }

    fun moveEntry(root: File, source: File, target: File) {
        if (ops.rename(source, target)) {
            return
        }
        val sourceType = lstatTypeBits(source)
            ?: throw FileNotFoundException("Source document not found: ${source.name}")
        if (sourceType == S_IFLNK) {
            throw FileNotFoundException("Failed to move symbolic link: ${source.name}")
        }
        if (sourceType != S_IFDIR && sourceType != S_IFREG) {
            throw FileNotFoundException(
                "Cannot fall back to copy-move for unsupported entry type (mode=0x${sourceType.toString(16)}): ${source.name}",
            )
        }
        try {
            copyRecursive(root, source, target, mutableSetOf())
        } catch (e: Exception) {
            cleanupPartialTarget(root, target, e)
            if (e is FileNotFoundException) {
                throw e
            }
            throw FileNotFoundException("Failed to move ${source.name}: ${e.message}").apply {
                initCause(e)
            }
        }
        val deleted = deleteRecursivelySafe(root, source)
        if (!deleted || entryExistsNoFollow(source)) {
            throw FileNotFoundException(
                "Copied ${source.name} to ${target.name}, but failed to remove source; target copy preserved",
            )
        }
    }

    private fun cleanupPartialTarget(root: File, target: File, failure: Exception) {
        if (!entryExistsNoFollow(target)) {
            return
        }
        val cleaned = deleteRecursivelySafe(root, target)
        if (!cleaned || entryExistsNoFollow(target)) {
            val message = "Failed to clean up partial target: ${target.absolutePath}"
            ops.logWarn(message)
            failure.addSuppressed(IOException(message))
        }
    }

    private fun copyRecursive(
        root: File,
        source: File,
        target: File,
        visited: MutableSet<Pair<Long, Long>>,
    ) {
        val stat = ops.lstatOrNull(source)
            ?: throw FileNotFoundException("Cannot stat source entry: ${source.name}")
        val typeBits = stat.typeBits
        when (typeBits) {
            S_IFLNK -> {
                throw FileNotFoundException("Cannot copy symbolic link: ${source.name}")
            }
            S_IFDIR -> {
                if (!isWithinCanonicalRoot(root, source)) {
                    throw FileNotFoundException("Source directory escapes workspace root")
                }
                val nodeKey = Pair(stat.dev, stat.ino)
                if (!visited.add(nodeKey)) {
                    throw FileNotFoundException("Directory cycle detected while copying: ${source.name}")
                }
                val children = ops.listFiles(source)
                    ?: throw FileNotFoundException("Failed to list source directory: ${source.name}")
                if (!entryExistsNoFollow(target) && !target.mkdirs()) {
                    throw FileNotFoundException("Failed to create target directory: ${target.name}")
                }
                for (child in children) {
                    copyRecursive(root, child, File(target, child.name), visited)
                }
            }
            S_IFREG -> {
                if (!isWithinCanonicalRoot(root, source)) {
                    throw FileNotFoundException("Source file escapes workspace root")
                }
                try {
                    source.inputStream().use { input ->
                        target.outputStream().use { output ->
                            input.copyTo(output)
                        }
                    }
                } catch (e: IOException) {
                    throw FileNotFoundException("Failed to copy file ${source.name}: ${e.message}").apply {
                        initCause(e)
                    }
                }
            }
            else -> {
                throw FileNotFoundException(
                    "Cannot copy unsupported entry type (mode=0x${typeBits.toString(16)}): ${source.name}",
                )
            }
        }
    }
}
