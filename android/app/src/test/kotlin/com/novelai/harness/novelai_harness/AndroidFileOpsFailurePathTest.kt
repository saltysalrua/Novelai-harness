package com.novelai.harness.novelai_harness

import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.Path
import java.nio.file.attribute.PosixFilePermission

/**
 * Pure-JVM failure-path verification suite for [WorkspaceFileOperations] and [ProotRootfsSwapper].
 * Uses real Linux POSIX filesystem semantics (symlinks, chmod 0000 unreadable dirs, FIFOs) plus
 * targeted fault injection for rename/delete failures.
 */
object AndroidFileOpsFailurePathTest {
    private fun posixModeToPermissions(mode: Int): Set<PosixFilePermission> {
        val perms = mutableSetOf<PosixFilePermission>()
        if ((mode and 0x100) != 0) perms.add(PosixFilePermission.OWNER_READ)
        if ((mode and 0x080) != 0) perms.add(PosixFilePermission.OWNER_WRITE)
        if ((mode and 0x040) != 0) perms.add(PosixFilePermission.OWNER_EXECUTE)
        if ((mode and 0x020) != 0) perms.add(PosixFilePermission.GROUP_READ)
        if ((mode and 0x010) != 0) perms.add(PosixFilePermission.GROUP_WRITE)
        if ((mode and 0x008) != 0) perms.add(PosixFilePermission.GROUP_EXECUTE)
        if ((mode and 0x004) != 0) perms.add(PosixFilePermission.OTHERS_READ)
        if ((mode and 0x002) != 0) perms.add(PosixFilePermission.OTHERS_WRITE)
        if ((mode and 0x001) != 0) perms.add(PosixFilePermission.OTHERS_EXECUTE)
        return perms
    }

    private fun realUnixStat(file: File): WorkspaceStatInfo? =
        try {
            val attrs = Files.readAttributes(
                file.toPath(),
                "unix:mode,dev,ino",
                LinkOption.NOFOLLOW_LINKS,
            )
            val mode = (attrs["mode"] as Number).toInt()
            val dev = (attrs["dev"] as Number).toLong()
            val ino = (attrs["ino"] as Number).toLong()
            WorkspaceStatInfo(mode = mode, dev = dev, ino = ino)
        } catch (_: Exception) {
            null
        }

    private fun realChmod(file: File, mode: Int) {
        Files.setPosixFilePermissions(file.toPath(), posixModeToPermissions(mode))
    }

    private fun realRemoveNoFollow(file: File): Boolean =
        try {
            Files.deleteIfExists(file.toPath())
            true
        } catch (_: Exception) {
            false
        }

    private class TestWorkspaceFsOps(
        var failRename: (File, File) -> Boolean = { _, _ -> false },
        var failRemove: (File) -> Boolean = { false },
        var statOverride: (File) -> WorkspaceStatInfo? = { null },
        val warnings: MutableList<String> = mutableListOf(),
    ) : WorkspaceFsOps {
        override fun lstatOrNull(file: File): WorkspaceStatInfo? =
            statOverride(file) ?: realUnixStat(file)

        override fun chmod(file: File, mode: Int) {
            realChmod(file, mode)
        }

        override fun removeNoFollow(file: File): Boolean {
            if (failRemove(file)) return false
            return realRemoveNoFollow(file)
        }

        override fun listFiles(dir: File): Array<File>? = dir.listFiles()

        override fun rename(source: File, target: File): Boolean {
            if (failRename(source, target)) return false
            return source.renameTo(target)
        }

        override fun logWarn(message: String, error: Throwable?) {
            warnings.add(message)
        }
    }

    private class TestRootfsFsOps(
        var failRename: (File, File) -> Boolean = { _, _ -> false },
        var failRemove: (File) -> Boolean = { false },
        val warnings: MutableList<String> = mutableListOf(),
    ) : RootfsFsOps {
        override fun lstatTypeBits(file: File): Int? = realUnixStat(file)?.typeBits

        override fun chmod(file: File, mode: Int) {
            realChmod(file, mode)
        }

        override fun removeNoFollow(file: File): Boolean {
            if (failRemove(file)) return false
            return realRemoveNoFollow(file)
        }

        override fun listFiles(dir: File): Array<File>? = dir.listFiles()

        override fun rename(source: File, target: File): Boolean {
            if (failRename(source, target)) return false
            return source.renameTo(target)
        }

        override fun logWarn(message: String, error: Throwable?) {
            warnings.add(message)
        }
    }

    private fun checkCond(condition: Boolean, message: String) {
        if (!condition) {
            throw AssertionError("ASSERTION FAILED: $message")
        }
    }

    private inline fun <reified T : Throwable> expectThrows(label: String, block: () -> Unit): T {
        try {
            block()
        } catch (t: Throwable) {
            if (t is T) {
                return t
            }
            throw AssertionError("$label: expected ${T::class.java.simpleName}, got ${t::class.java.name}: ${t.message}", t)
        }
        throw AssertionError("$label: expected ${T::class.java.simpleName}, but no exception was thrown")
    }

    private fun withTempDir(name: String, block: (File) -> Unit) {
        val dir = Files.createTempDirectory("salttoast_android_test_$name").toFile()
        try {
            block(dir)
        } finally {
            forceCleanup(dir)
        }
    }

    private fun forceCleanup(file: File) {
        val stat = realUnixStat(file) ?: return
        if (stat.typeBits == WorkspaceFileOperations.S_IFDIR) {
            try {
                realChmod(file, 0x1C0)
            } catch (_: Exception) {
                // best-effort test cleanup
            }
            file.listFiles()?.forEach { forceCleanup(it) }
        }
        realRemoveNoFollow(file)
    }

    private fun createValidRootfs(dir: File, version: String) {
        dir.mkdirs()
        File(dir, ProotRootfsSwapper.READY_MARKER).writeText("distro=ubuntu\nversion=$version\n")
        val binDir = File(dir, "bin").apply { mkdirs() }
        File(binDir, "sh").writeText("#!/bin/sh\necho $version\n")
        val etcDir = File(dir, "etc").apply { mkdirs() }
        File(etcDir, "version").writeText(version)
    }

    // --- WorkspaceFileOperations tests ---

    private fun testWorkspaceRenameFailureHappyPath() = withTempDir("ws_rename_ok") { root ->
        val src = File(root, "src_dir").apply { mkdirs() }
        File(src, "top.txt").writeText("top-content")
        val roSub = File(src, "ro_sub").apply { mkdirs() }
        File(roSub, "nested.txt").writeText("nested-content")
        realChmod(roSub, 0x140) // 0500: readable & searchable, not writable

        val dstParent = File(root, "dst").apply { mkdirs() }
        val dst = File(dstParent, "src_dir")
        val fsOps = TestWorkspaceFsOps(failRename = { _, _ -> true })
        val ops = WorkspaceFileOperations(fsOps)

        ops.moveEntry(root.canonicalFile, src, dst)

        checkCond(realUnixStat(src) == null, "source should be removed after complete copy-move")
        checkCond(File(dst, "top.txt").readText() == "top-content", "top.txt content mismatch")
        checkCond(File(dst, "ro_sub/nested.txt").readText() == "nested-content", "nested.txt content mismatch")
    }

    private fun testWorkspaceUnreadableSubdirPreservesSource() = withTempDir("ws_unreadable_subdir") { root ->
        val src = File(root, "project").apply { mkdirs() }
        File(src, "a_notes.txt").writeText("important user notes")
        val locked = File(src, "locked_sub").apply { mkdirs() }
        File(locked, "secret.txt").writeText("must-not-be-deleted")
        realChmod(locked, 0x000) // listFiles() == null on non-root Linux

        val dstParent = File(root, "dest").apply { mkdirs() }
        val dst = File(dstParent, "project")
        val fsOps = TestWorkspaceFsOps(failRename = { _, _ -> true })
        val ops = WorkspaceFileOperations(fsOps)

        val err = expectThrows<FileNotFoundException>("unreadable subdir move fallback") {
            ops.moveEntry(root.canonicalFile, src, dst)
        }
        checkCond(err.message?.contains("Failed to list source directory") == true, "unexpected error: ${err.message}")
        checkCond(realUnixStat(dst) == null, "partial target directory must be cleaned up")

        // Verify source contents are 100% preserved
        realChmod(locked, 0x1C0)
        checkCond(File(src, "a_notes.txt").readText() == "important user notes", "a_notes.txt must remain intact")
        checkCond(File(locked, "secret.txt").readText() == "must-not-be-deleted", "secret.txt must remain intact")
    }

    private fun testWorkspaceMixedEntriesWithSymlinkPreservesSource() = withTempDir("ws_mixed_symlink") { root ->
        val src = File(root, "mixed").apply { mkdirs() }
        File(src, "01_keep.txt").writeText("keep-this-file")
        Files.createSymbolicLink(File(src, "99_link").toPath(), Path.of("01_keep.txt"))

        val dstParent = File(root, "dest").apply { mkdirs() }
        val dst = File(dstParent, "mixed")
        val fsOps = TestWorkspaceFsOps(failRename = { _, _ -> true })
        val ops = WorkspaceFileOperations(fsOps)

        val err = expectThrows<FileNotFoundException>("mixed symlink move fallback") {
            ops.moveEntry(root.canonicalFile, src, dst)
        }
        checkCond(err.message?.contains("symbolic link") == true, "unexpected error: ${err.message}")
        checkCond(realUnixStat(dst) == null, "partial target must be cleaned up when symlink encountered")
        checkCond(File(src, "01_keep.txt").readText() == "keep-this-file", "source regular file must be preserved")
        checkCond(
            realUnixStat(File(src, "99_link"))?.typeBits == WorkspaceFileOperations.S_IFLNK,
            "source symlink must be preserved",
        )
    }

    private fun testWorkspaceMixedEntriesWithSpecialFilePreservesSource() = withTempDir("ws_mixed_special") { root ->
        val src = File(root, "mixed_special").apply { mkdirs() }
        File(src, "01_doc.txt").writeText("doc-data")
        val fakeFifo = File(src, "99_fifo").apply { writeText("placeholder") }

        val dstParent = File(root, "dest").apply { mkdirs() }
        val dst = File(dstParent, "mixed_special")
        val fsOps = TestWorkspaceFsOps(
            failRename = { _, _ -> true },
            statOverride = { f ->
                if (f.absolutePath == fakeFifo.absolutePath) {
                    WorkspaceStatInfo(mode = 0x1000 or 0x180, dev = 1L, ino = 999L) // S_IFIFO
                } else {
                    null
                }
            },
        )
        val ops = WorkspaceFileOperations(fsOps)

        val err = expectThrows<FileNotFoundException>("mixed special entry move fallback") {
            ops.moveEntry(root.canonicalFile, src, dst)
        }
        checkCond(err.message?.contains("unsupported entry type") == true, "unexpected error: ${err.message}")
        checkCond(realUnixStat(dst) == null, "partial target must be cleaned up for unsupported entry")
        checkCond(File(src, "01_doc.txt").readText() == "doc-data", "source doc must remain intact")
        checkCond(fakeFifo.exists(), "source special entry must remain intact")
    }

    private fun testWorkspaceDeleteFailureReportsErrorAndPreservesTarget() = withTempDir("ws_delete_fail") { root ->
        val src = File(root, "to_move").apply { mkdirs() }
        File(src, "file1.txt").writeText("alpha-payload")
        val stuckFile = File(src, "file2.txt").apply { writeText("beta-payload") }

        val dstParent = File(root, "dest").apply { mkdirs() }
        val dst = File(dstParent, "to_move")
        val fsOps = TestWorkspaceFsOps(
            failRename = { _, _ -> true },
            failRemove = { f -> f.absolutePath == stuckFile.absolutePath },
        )
        val ops = WorkspaceFileOperations(fsOps)

        val err = expectThrows<FileNotFoundException>("source delete failure after copy") {
            ops.moveEntry(root.canonicalFile, src, dst)
        }
        checkCond(err.message?.contains("failed to remove source") == true, "unexpected error: ${err.message}")
        // Complete copy in target MUST be preserved with exact contents
        checkCond(File(dst, "file1.txt").readText() == "alpha-payload", "target file1.txt must be preserved")
        checkCond(File(dst, "file2.txt").readText() == "beta-payload", "target file2.txt must be preserved")
        checkCond(stuckFile.readText() == "beta-payload", "undeleted source file2.txt should still exist")
    }

    // --- ProotRootfsSwapper tests ---

    private fun testProotInterruptedSwapRestartRecovery() = withTempDir("proot_restart_recover") { base ->
        val finalDir = File(base, "ubuntu")
        val backupDir = File(base, "ubuntu_backup")
        // Simulate crash right after finalDir -> backupDir: finalDir is absent, backupDir holds v1
        createValidRootfs(backupDir, "v1")

        val swapper = ProotRootfsSwapper(TestRootfsFsOps())
        checkCond(!swapper.isValidRootfsDir(finalDir), "finalDir should be absent before recovery")
        checkCond(swapper.recoverPendingBackup(finalDir, backupDir), "recoverPendingBackup should restore v1")
        checkCond(swapper.isValidRootfsDir(finalDir), "finalDir should be valid after recovery")
        checkCond(File(finalDir, "etc/version").readText() == "v1", "restored rootfs version should be v1")
        checkCond(realUnixStat(backupDir) == null, "backupDir should be moved to finalDir")
    }

    private fun testProotRollbackFailureAndSubsequentSetupFailures() = withTempDir("proot_rollback_and_retry") { base ->
        val finalDir = File(base, "ubuntu")
        val backupDir = File(base, "ubuntu_backup")
        val staging1 = File(base, "ubuntu_staging_1")
        createValidRootfs(finalDir, "v1")
        createValidRootfs(staging1, "v2")

        // Step 1: Activation fails AND rollback fails -> backupDir must remain intact with v1
        val fsOps1 = TestRootfsFsOps(
            failRename = { src, dst ->
                (src == staging1 && dst == finalDir) || (src == backupDir && dst == finalDir)
            },
        )
        val swapper1 = ProotRootfsSwapper(fsOps1)
        val err1 = expectThrows<IllegalStateException>("activation + rollback failure") {
            swapper1.activateStagingRootfs(staging1, finalDir, backupDir)
        }
        checkCond(err1.message?.contains("回滚恢复失败") == true, "unexpected error1: ${err1.message}")
        checkCond(realUnixStat(finalDir) == null, "finalDir should be absent after failed rollback")
        checkCond(swapper1.isValidRootfsDir(backupDir), "backupDir must remain valid after rollback failure")
        checkCond(File(backupDir, "etc/version").readText() == "v1", "backupDir must still contain v1")

        // Step 2: Next setup attempt ALSO fails activation & rollback -> backupDir MUST NOT be deleted!
        val staging2 = File(base, "ubuntu_staging_2")
        createValidRootfs(staging2, "v3")
        val fsOps2 = TestRootfsFsOps(
            failRename = { src, dst ->
                (src == staging2 && dst == finalDir) || (src == backupDir && dst == finalDir)
            },
        )
        val swapper2 = ProotRootfsSwapper(fsOps2)
        val err2 = expectThrows<IllegalStateException>("repeated setup failure") {
            swapper2.activateStagingRootfs(staging2, finalDir, backupDir)
        }
        checkCond(err2.message?.contains("回滚恢复失败") == true, "unexpected error2: ${err2.message}")
        checkCond(swapper2.isValidRootfsDir(backupDir), "backupDir must STILL remain valid after second failure")
        checkCond(File(backupDir, "etc/version").readText() == "v1", "backupDir must STILL contain v1")

        // Step 3: Another setup fails activation, but rollback SUCCEEDS -> v1 restored to finalDir!
        val staging3 = File(base, "ubuntu_staging_3")
        createValidRootfs(staging3, "v4")
        val fsOps3 = TestRootfsFsOps(
            failRename = { src, dst -> src == staging3 && dst == finalDir },
        )
        val swapper3 = ProotRootfsSwapper(fsOps3)
        val err3 = expectThrows<IllegalStateException>("activation failure with working rollback") {
            swapper3.activateStagingRootfs(staging3, finalDir, backupDir)
        }
        checkCond(err3.message?.contains("已回滚至旧版本") == true, "unexpected error3: ${err3.message}")
        checkCond(swapper3.isValidRootfsDir(finalDir), "finalDir should be restored by rollback")
        checkCond(File(finalDir, "etc/version").readText() == "v1", "finalDir should contain v1")
        checkCond(realUnixStat(backupDir) == null, "backupDir moved back to finalDir")

        // Step 4: Final setup succeeds -> finalDir becomes v5, obsolete backupDir is removed
        val staging4 = File(base, "ubuntu_staging_4")
        createValidRootfs(staging4, "v5")
        val swapper4 = ProotRootfsSwapper(TestRootfsFsOps())
        swapper4.activateStagingRootfs(staging4, finalDir, backupDir)
        checkCond(swapper4.isValidRootfsDir(finalDir), "finalDir should be valid v5")
        checkCond(File(finalDir, "etc/version").readText() == "v5", "finalDir should contain v5")
        checkCond(realUnixStat(backupDir) == null, "obsolete backupDir should be deleted after v5 activation")
    }

    private fun testProotCorruptFinalPreservesRecoverableBackup() = withTempDir("proot_corrupt_final") { base ->
        val finalDir = File(base, "ubuntu").apply { mkdirs() }
        File(finalDir, "broken.txt").writeText("incomplete")
        val backupDir = File(base, "ubuntu_backup")
        createValidRootfs(backupDir, "v1")
        val staging = File(base, "ubuntu_staging")
        createValidRootfs(staging, "v2")

        val fsOps = TestRootfsFsOps(failRename = { src, dst -> src == staging && dst == finalDir })
        val swapper = ProotRootfsSwapper(fsOps)
        expectThrows<IllegalStateException>("corrupt final + activation fail") {
            swapper.activateStagingRootfs(staging, finalDir, backupDir)
        }
        checkCond(swapper.isValidRootfsDir(finalDir), "valid backupDir should replace corrupt finalDir on rollback")
        checkCond(File(finalDir, "etc/version").readText() == "v1", "restored version must be v1")
    }

    private fun testProotResetChecksBothDeletionResults() = withTempDir("proot_reset_checks") { base ->
        val finalDir = File(base, "ubuntu")
        val backupDir = File(base, "ubuntu_backup")
        createValidRootfs(finalDir, "v2")
        createValidRootfs(backupDir, "v1")

        // 1. finalDir deletion fails -> throws IOException and does NOT destroy backupDir
        val stuckInFinal = File(finalDir, "etc/version")
        val swapperFinalFail = ProotRootfsSwapper(
            TestRootfsFsOps(failRemove = { it.absolutePath == stuckInFinal.absolutePath }),
        )
        expectThrows<IOException>("reset finalDir failure") {
            swapperFinalFail.resetRootfs(finalDir, backupDir)
        }
        checkCond(swapperFinalFail.isValidRootfsDir(backupDir), "backupDir must remain untouched when finalDir reset fails")

        // 2. finalDir succeeds, backupDir deletion fails -> throws IOException explicitly
        val stuckInBackup = File(backupDir, "etc/version")
        val swapperBackupFail = ProotRootfsSwapper(
            TestRootfsFsOps(failRemove = { it.absolutePath == stuckInBackup.absolutePath }),
        )
        val err = expectThrows<IOException>("reset backupDir failure") {
            swapperBackupFail.resetRootfs(finalDir, backupDir)
        }
        checkCond(err.message?.contains("备份目录") == true, "unexpected reset error: ${err.message}")
        checkCond(realUnixStat(finalDir) == null, "finalDir should be deleted")
        checkCond(stuckInBackup.exists(), "stuck backup file still exists")

        // 3. Clean reset succeeds
        val cleanSwapper = ProotRootfsSwapper(TestRootfsFsOps())
        cleanSwapper.resetRootfs(finalDir, backupDir)
        checkCond(realUnixStat(finalDir) == null && realUnixStat(backupDir) == null, "both dirs deleted")
    }

    @JvmStatic
    fun main(args: Array<String>) {
        val tests = listOf(
            "testWorkspaceRenameFailureHappyPath" to ::testWorkspaceRenameFailureHappyPath,
            "testWorkspaceUnreadableSubdirPreservesSource" to ::testWorkspaceUnreadableSubdirPreservesSource,
            "testWorkspaceMixedEntriesWithSymlinkPreservesSource" to ::testWorkspaceMixedEntriesWithSymlinkPreservesSource,
            "testWorkspaceMixedEntriesWithSpecialFilePreservesSource" to ::testWorkspaceMixedEntriesWithSpecialFilePreservesSource,
            "testWorkspaceDeleteFailureReportsErrorAndPreservesTarget" to ::testWorkspaceDeleteFailureReportsErrorAndPreservesTarget,
            "testProotInterruptedSwapRestartRecovery" to ::testProotInterruptedSwapRestartRecovery,
            "testProotRollbackFailureAndSubsequentSetupFailures" to ::testProotRollbackFailureAndSubsequentSetupFailures,
            "testProotCorruptFinalPreservesRecoverableBackup" to ::testProotCorruptFinalPreservesRecoverableBackup,
            "testProotResetChecksBothDeletionResults" to ::testProotResetChecksBothDeletionResults,
        )
        for ((name, fn) in tests) {
            fn()
            println("PASS: $name")
        }
        println("ALL ${tests.size} ANDROID FAILURE-PATH TESTS PASSED")
    }
}
