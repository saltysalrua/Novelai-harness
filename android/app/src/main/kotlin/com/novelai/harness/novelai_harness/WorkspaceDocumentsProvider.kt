package com.novelai.harness.novelai_harness

import android.content.res.AssetFileDescriptor
import android.database.Cursor
import android.database.MatrixCursor
import android.graphics.Point
import android.os.Build
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract.Document
import android.provider.DocumentsContract.Root
import android.provider.DocumentsProvider
import android.webkit.MimeTypeMap
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException

/**
 * 将应用私有工作区目录 (`<filesDir>/agent_workspace`) 通过 Android SAF (Storage Access Framework)
 * 暴露给系统文件管理器及 MT 管理器等第三方文件管理器（与 TermuxDocumentsProvider 机制一致）。
 *
 * 安全边界：严格限定在 `<filesDir>/agent_workspace` 规范化路径内部，禁止 `..` 与符号链接逃逸，
 * 绝不暴露应用数据库、密钥存储或其他私有目录。
 */
class WorkspaceDocumentsProvider : DocumentsProvider() {
    companion object {
        private const val ROOT_ID = "novelai_workspace"
        private const val ROOT_DOC_ID = ""
        private const val WORKSPACE_DIR_NAME = "agent_workspace"

        private val DEFAULT_ROOT_PROJECTION = arrayOf(
            Root.COLUMN_ROOT_ID,
            Root.COLUMN_MIME_TYPES,
            Root.COLUMN_FLAGS,
            Root.COLUMN_ICON,
            Root.COLUMN_TITLE,
            Root.COLUMN_SUMMARY,
            Root.COLUMN_DOCUMENT_ID,
            Root.COLUMN_AVAILABLE_BYTES,
        )

        private val DEFAULT_DOCUMENT_PROJECTION = arrayOf(
            Document.COLUMN_DOCUMENT_ID,
            Document.COLUMN_MIME_TYPE,
            Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_LAST_MODIFIED,
            Document.COLUMN_FLAGS,
            Document.COLUMN_SIZE,
        )
    }

    override fun onCreate(): Boolean = true

    private fun workspaceRootDir(): File {
        val ctx = context ?: throw FileNotFoundException("Context unavailable")
        val dir = File(ctx.filesDir, WORKSPACE_DIR_NAME)
        if (!dir.exists()) {
            dir.mkdirs()
        }
        return dir.canonicalFile
    }

    private fun resolveSafeFile(documentId: String): File {
        val root = workspaceRootDir()
        val trimmed = documentId.trim().trimStart('/').replace('\\', '/')
        if (trimmed.isEmpty() || trimmed == ".") {
            return root
        }
        val segments = trimmed.split('/').filter { it.isNotEmpty() && it != "." }
        if (segments.any { it == ".." }) {
            throw FileNotFoundException("Invalid document path: $documentId")
        }
        var current = root
        for (segment in segments) {
            current = File(current, segment)
        }
        val canonical =
            try {
                current.canonicalFile
            } catch (e: IOException) {
                throw FileNotFoundException("Failed to resolve path: ${e.message}")
            }
        val rootPath = root.path
        val targetPath = canonical.path
        val insideRoot =
            targetPath == rootPath || targetPath.startsWith("$rootPath${File.separator}")
        if (!insideRoot) {
            throw FileNotFoundException("Path escapes workspace root: $documentId")
        }
        return canonical
    }

    private fun toDocumentId(file: File): String {
        val root = workspaceRootDir()
        val canonical = file.canonicalFile
        if (canonical.path == root.path) return ROOT_DOC_ID
        val prefix = "${root.path}${File.separator}"
        if (!canonical.path.startsWith(prefix)) {
            throw FileNotFoundException("File outside workspace root")
        }
        return canonical.path.substring(prefix.length).replace(File.separatorChar, '/')
    }

    override fun queryRoots(projection: Array<out String>?): Cursor {
        val root = workspaceRootDir()
        val result = MatrixCursor(projection ?: DEFAULT_ROOT_PROJECTION)
        var flags = Root.FLAG_SUPPORTS_CREATE or Root.FLAG_LOCAL_ONLY
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            flags = flags or Root.FLAG_SUPPORTS_IS_CHILD
        }
        result.newRow().apply {
            add(Root.COLUMN_ROOT_ID, ROOT_ID)
            add(Root.COLUMN_DOCUMENT_ID, ROOT_DOC_ID)
            add(Root.COLUMN_TITLE, "NovelAI Harness")
            add(Root.COLUMN_SUMMARY, "Agent Workspace")
            add(Root.COLUMN_FLAGS, flags)
            add(Root.COLUMN_MIME_TYPES, "*/*")
            add(Root.COLUMN_ICON, R.mipmap.ic_launcher)
            add(Root.COLUMN_AVAILABLE_BYTES, root.usableSpace)
        }
        return result
    }

    override fun queryDocument(documentId: String, projection: Array<out String>?): Cursor {
        val result = MatrixCursor(projection ?: DEFAULT_DOCUMENT_PROJECTION)
        val file = resolveSafeFile(documentId)
        if (!file.exists()) {
            throw FileNotFoundException("Document not found: $documentId")
        }
        includeFile(result, file)
        return result
    }

    override fun queryChildDocuments(
        parentDocumentId: String,
        projection: Array<out String>?,
        sortOrder: String?,
    ): Cursor {
        val result = MatrixCursor(projection ?: DEFAULT_DOCUMENT_PROJECTION)
        val parent = resolveSafeFile(parentDocumentId)
        if (!parent.isDirectory) {
            return result
        }
        val children = parent.listFiles().orEmpty()
        children.sortWith(
            compareBy<File>({ !it.isDirectory }, { it.name.lowercase() }),
        )
        for (child in children) {
            if (isInsideWorkspace(child)) {
                includeFile(result, child)
            }
        }
        return result
    }

    override fun isChildDocument(parentDocumentId: String, documentId: String): Boolean {
        return try {
            val parent = resolveSafeFile(parentDocumentId)
            val child = resolveSafeFile(documentId)
            if (parent.path == child.path) return true
            child.path.startsWith("${parent.path}${File.separator}")
        } catch (_: Exception) {
            false
        }
    }

    override fun getDocumentType(documentId: String): String {
        val file = resolveSafeFile(documentId)
        return mimeTypeForFile(file)
    }

    override fun openDocument(
        documentId: String,
        mode: String,
        signal: CancellationSignal?,
    ): ParcelFileDescriptor {
        val file = resolveSafeFile(documentId)
        val accessMode = ParcelFileDescriptor.parseMode(mode)
        return ParcelFileDescriptor.open(file, accessMode)
    }

    override fun openDocumentThumbnail(
        documentId: String,
        sizeHint: Point?,
        signal: CancellationSignal?,
    ): AssetFileDescriptor {
        val file = resolveSafeFile(documentId)
        if (!file.isFile) {
            throw FileNotFoundException("Not a regular file: $documentId")
        }
        val pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        return AssetFileDescriptor(pfd, 0, AssetFileDescriptor.UNKNOWN_LENGTH)
    }

    override fun createDocument(
        parentDocumentId: String,
        mimeType: String,
        displayName: String,
    ): String {
        val parent = resolveSafeFile(parentDocumentId)
        if (!parent.isDirectory) {
            throw FileNotFoundException("Parent is not a directory: $parentDocumentId")
        }
        val cleanName = sanitizeDisplayName(displayName)
        val target = resolveUniqueChild(parent, cleanName, mimeType == Document.MIME_TYPE_DIR)
        if (mimeType == Document.MIME_TYPE_DIR) {
            if (!target.mkdir()) {
                throw FileNotFoundException("Failed to create directory: ${target.name}")
            }
        } else {
            try {
                if (!target.createNewFile()) {
                    throw FileNotFoundException("Failed to create file: ${target.name}")
                }
            } catch (e: IOException) {
                throw FileNotFoundException("Failed to create file: ${e.message}")
            }
        }
        return toDocumentId(target)
    }

    override fun renameDocument(documentId: String, displayName: String): String {
        if (documentId.isEmpty()) {
            throw FileNotFoundException("Cannot rename workspace root")
        }
        val source = resolveSafeFile(documentId)
        val parent = source.parentFile ?: throw FileNotFoundException("Missing parent")
        val cleanName = sanitizeDisplayName(displayName)
        val target = File(parent, cleanName)
        if (!isInsideWorkspace(target)) {
            throw FileNotFoundException("Invalid rename target")
        }
        if (target.exists()) {
            throw FileNotFoundException("Target already exists: $cleanName")
        }
        if (!source.renameTo(target)) {
            throw FileNotFoundException("Failed to rename ${source.name} to $cleanName")
        }
        return toDocumentId(target)
    }

    override fun deleteDocument(documentId: String) {
        if (documentId.isEmpty()) {
            throw FileNotFoundException("Cannot delete workspace root")
        }
        val file = resolveSafeFile(documentId)
        if (!file.exists()) return
        if (!deleteRecursivelySafe(file)) {
            throw FileNotFoundException("Failed to delete $documentId")
        }
    }

    override fun removeDocument(documentId: String, parentDocumentId: String) {
        deleteDocument(documentId)
    }

    override fun moveDocument(
        sourceDocumentId: String,
        sourceParentDocumentId: String,
        targetParentDocumentId: String,
    ): String {
        if (sourceDocumentId.isEmpty()) {
            throw FileNotFoundException("Cannot move workspace root")
        }
        val source = resolveSafeFile(sourceDocumentId)
        val targetParent = resolveSafeFile(targetParentDocumentId)
        if (!targetParent.isDirectory) {
            throw FileNotFoundException("Target parent is not a directory")
        }
        val target = resolveUniqueChild(targetParent, source.name, source.isDirectory)
        if (source.renameTo(target)) {
            return toDocumentId(target)
        }
        copyRecursive(source, target)
        deleteRecursivelySafe(source)
        return toDocumentId(target)
    }

    override fun copyDocument(sourceDocumentId: String, targetParentDocumentId: String): String {
        if (sourceDocumentId.isEmpty()) {
            throw FileNotFoundException("Cannot copy workspace root")
        }
        val source = resolveSafeFile(sourceDocumentId)
        val targetParent = resolveSafeFile(targetParentDocumentId)
        if (!targetParent.isDirectory) {
            throw FileNotFoundException("Target parent is not a directory")
        }
        val target = resolveUniqueChild(targetParent, source.name, source.isDirectory)
        copyRecursive(source, target)
        return toDocumentId(target)
    }

    private fun isInsideWorkspace(file: File): Boolean {
        return try {
            val root = workspaceRootDir()
            val canonical = file.canonicalFile
            canonical.path == root.path ||
                canonical.path.startsWith("${root.path}${File.separator}")
        } catch (_: Exception) {
            false
        }
    }

    private fun includeFile(cursor: MatrixCursor, file: File) {
        val docId = toDocumentId(file)
        val isRoot = docId.isEmpty()
        val mimeType = mimeTypeForFile(file)
        var flags = 0
        if (file.isDirectory) {
            if (file.canWrite()) {
                flags = flags or Document.FLAG_DIR_SUPPORTS_CREATE
            }
        } else if (file.canWrite()) {
            flags = flags or Document.FLAG_SUPPORTS_WRITE
        }
        if (!isRoot && (file.parentFile?.canWrite() == true)) {
            flags = flags or Document.FLAG_SUPPORTS_DELETE
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                flags = flags or Document.FLAG_SUPPORTS_RENAME
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                flags = flags or Document.FLAG_SUPPORTS_MOVE or Document.FLAG_SUPPORTS_COPY
            }
        }
        if (!file.isDirectory && mimeType.startsWith("image/")) {
            flags = flags or Document.FLAG_SUPPORTS_THUMBNAIL
        }

        cursor.newRow().apply {
            add(Document.COLUMN_DOCUMENT_ID, docId)
            add(Document.COLUMN_DISPLAY_NAME, if (isRoot) "agent_workspace" else file.name)
            add(Document.COLUMN_SIZE, if (file.isDirectory) 0L else file.length())
            add(Document.COLUMN_MIME_TYPE, mimeType)
            add(Document.COLUMN_LAST_MODIFIED, file.lastModified())
            add(Document.COLUMN_FLAGS, flags)
        }
    }

    private fun mimeTypeForFile(file: File): String {
        if (file.isDirectory) return Document.MIME_TYPE_DIR
        val ext = file.extension.lowercase()
        if (ext.isEmpty()) return "application/octet-stream"
        return when (ext) {
            "mp4", "m4v" -> "video/mp4"
            "webm" -> "video/webm"
            "mov" -> "video/quicktime"
            "mkv" -> "video/x-matroska"
            "avi" -> "video/x-msvideo"
            "png" -> "image/png"
            "jpg", "jpeg" -> "image/jpeg"
            "webp" -> "image/webp"
            "gif" -> "image/gif"
            "bmp" -> "image/bmp"
            "svg" -> "image/svg+xml"
            "json", "jsonl" -> "application/json"
            "md", "markdown" -> "text/markdown"
            "py" -> "text/x-python"
            "dart", "txt", "log", "yaml", "yml", "toml", "csv", "sh" -> "text/plain"
            else ->
                MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
                    ?: "application/octet-stream"
        }
    }

    private fun sanitizeDisplayName(raw: String): String {
        val cleaned = raw.replace('/', '_').replace('\\', '_').trim()
        if (cleaned.isEmpty() || cleaned == "." || cleaned == "..") {
            throw FileNotFoundException("Invalid display name: $raw")
        }
        return cleaned
    }

    private fun resolveUniqueChild(parent: File, name: String, isDir: Boolean): File {
        var candidate = File(parent, name)
        if (!candidate.exists()) return candidate
        val dotIdx = if (isDir) -1 else name.lastIndexOf('.')
        val base = if (dotIdx > 0) name.substring(0, dotIdx) else name
        val ext = if (dotIdx > 0) name.substring(dotIdx) else ""
        var index = 1
        while (candidate.exists()) {
            candidate = File(parent, "$base ($index)$ext")
            index++
        }
        return candidate
    }

    private fun deleteRecursivelySafe(file: File): Boolean {
        if (file.isDirectory) {
            file.listFiles()?.forEach { child ->
                deleteRecursivelySafe(child)
            }
        }
        return file.delete()
    }

    private fun copyRecursive(source: File, target: File) {
        if (source.isDirectory) {
            if (!target.exists() && !target.mkdirs()) {
                throw FileNotFoundException("Failed to create target directory: ${target.name}")
            }
            source.listFiles()?.forEach { child ->
                copyRecursive(child, File(target, child.name))
            }
        } else {
            try {
                source.inputStream().use { input ->
                    target.outputStream().use { output ->
                        input.copyTo(output)
                    }
                }
            } catch (e: IOException) {
                throw FileNotFoundException("Failed to copy file: ${e.message}")
            }
        }
    }
}
