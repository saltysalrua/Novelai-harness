package com.novelai.harness.novelai_harness

import java.io.File
import java.io.IOException

internal interface RootfsFsOps {
    fun lstatTypeBits(file: File): Int?
    fun chmod(file: File, mode: Int)
    fun removeNoFollow(file: File): Boolean
    fun listFiles(dir: File): Array<File>?
    fun rename(source: File, target: File): Boolean
    fun logWarn(message: String, error: Throwable? = null)
}

internal class ProotRootfsSwapper(
    private val ops: RootfsFsOps,
) {
    companion object {
        const val READY_MARKER = ".novelai_rootfs_ready"
        const val S_IFMT = 0xF000
        const val S_IFREG = 0x8000
        const val S_IFDIR = 0x4000
        const val S_IFLNK = 0xA000
    }

    fun isValidRootfsDir(dir: File): Boolean {
        val readyType = ops.lstatTypeBits(File(dir, READY_MARKER))
        if (readyType != S_IFREG) return false
        val binShType = ops.lstatTypeBits(File(dir, "bin/sh"))
        val usrBinShType = ops.lstatTypeBits(File(dir, "usr/bin/sh"))
        return binShType == S_IFREG ||
            binShType == S_IFLNK ||
            usrBinShType == S_IFREG ||
            usrBinShType == S_IFLNK
    }

    fun deleteRecursivelySafe(root: File): Boolean {
        val typeBits = ops.lstatTypeBits(root) ?: return true
        if (typeBits == S_IFLNK) {
            return ops.removeNoFollow(root) && ops.lstatTypeBits(root) == null
        }
        if (typeBits == S_IFDIR) {
            try {
                ops.chmod(root, 0x1C0)
            } catch (e: Exception) {
                ops.logWarn("无法调整目录权限以进行清理: ${root.absolutePath}", e)
            }
            val children = ops.listFiles(root) ?: return false
            var allDeleted = true
            for (child in children) {
                if (!deleteRecursivelySafe(child)) {
                    allDeleted = false
                }
            }
            if (!allDeleted) {
                return false
            }
        }
        return ops.removeNoFollow(root) && ops.lstatTypeBits(root) == null
    }

    /**
     * 在写锁内检查是否存在因交换中断或回滚失败残留的待恢复备份；
     * 若 finalDir 缺失或不可用且 backupDir 为可用安装，则尝试恢复为 finalDir。
     */
    fun recoverPendingBackup(finalDir: File, backupDir: File): Boolean {
        val finalExists = ops.lstatTypeBits(finalDir) != null
        if (finalExists && isValidRootfsDir(finalDir)) {
            return false
        }
        val backupExists = ops.lstatTypeBits(backupDir) != null
        if (!backupExists || !isValidRootfsDir(backupDir)) {
            return false
        }
        if (finalExists) {
            val cleanedFinal = deleteRecursivelySafe(finalDir)
            if (!cleanedFinal || ops.lstatTypeBits(finalDir) != null) {
                ops.logWarn("无法清理不可用的 rootfs 目录以恢复待恢复备份: ${finalDir.absolutePath}")
                return false
            }
        }
        val restored = ops.rename(backupDir, finalDir) && isValidRootfsDir(finalDir)
        if (!restored) {
            ops.logWarn("从待恢复备份恢复 rootfs 失败，保留备份目录: ${backupDir.absolutePath}")
        }
        return restored
    }

    /**
     * 在写锁内将已准备好的 stagingDir 原子切换至 finalDir：
     * - 仅在确认存在可用安装后才删除确实过期的 backupDir；
     * - 若 finalDir 缺失/不可用而 backupDir 可用，将其视为待恢复备份并保留直至新安装激活成功；
     * - 激活失败时尝试回滚并检查回滚结果；回滚失败时保留 backupDir 并明确报错。
     */
    fun activateStagingRootfs(stagingDir: File, finalDir: File, backupDir: File) {
        if (!isValidRootfsDir(stagingDir)) {
            throw IllegalStateException("待激活的 Linux rootfs 目录不完整: ${stagingDir.absolutePath}")
        }
        finalDir.parentFile?.mkdirs()

        val finalExists = ops.lstatTypeBits(finalDir) != null
        val finalUsable = finalExists && isValidRootfsDir(finalDir)
        val backupExists = ops.lstatTypeBits(backupDir) != null
        val backupUsable = backupExists && isValidRootfsDir(backupDir)

        var hasRecoverableBackup = false

        if (finalUsable) {
            if (backupExists) {
                val deletedBackup = deleteRecursivelySafe(backupDir)
                if (!deletedBackup || ops.lstatTypeBits(backupDir) != null) {
                    throw IOException("无法清理过期的 rootfs 备份目录: ${backupDir.absolutePath}")
                }
            }
            if (!ops.rename(finalDir, backupDir)) {
                throw IOException("无法备份现有 Linux rootfs 目录")
            }
            hasRecoverableBackup = true
        } else if (backupUsable) {
            if (finalExists) {
                val deletedFinal = deleteRecursivelySafe(finalDir)
                if (!deletedFinal || ops.lstatTypeBits(finalDir) != null) {
                    throw IOException(
                        "无法清理不可用的 Linux rootfs 目录: ${finalDir.absolutePath}；可恢复备份已保留在: ${backupDir.absolutePath}",
                    )
                }
            }
            hasRecoverableBackup = true
        } else {
            if (backupExists) {
                val deletedBackup = deleteRecursivelySafe(backupDir)
                if (!deletedBackup || ops.lstatTypeBits(backupDir) != null) {
                    throw IOException("无法清理无效的 rootfs 备份目录: ${backupDir.absolutePath}")
                }
            }
            if (finalExists) {
                val deletedFinal = deleteRecursivelySafe(finalDir)
                if (!deletedFinal || ops.lstatTypeBits(finalDir) != null) {
                    throw IOException("无法清理无效的 Linux rootfs 目录: ${finalDir.absolutePath}")
                }
            }
        }

        val activated = ops.rename(stagingDir, finalDir)
        if (!activated || !isValidRootfsDir(finalDir)) {
            if (activated && ops.lstatTypeBits(finalDir) != null) {
                if (!deleteRecursivelySafe(finalDir) || ops.lstatTypeBits(finalDir) != null) {
                    ops.logWarn("清理校验失败的新 rootfs 目录失败: ${finalDir.absolutePath}")
                }
            }
            if (hasRecoverableBackup && ops.lstatTypeBits(backupDir) != null) {
                val rolledBack =
                    ops.lstatTypeBits(finalDir) == null &&
                        ops.rename(backupDir, finalDir) &&
                        isValidRootfsDir(finalDir)
                if (rolledBack) {
                    throw IllegalStateException("无法激活已解压的 Linux rootfs 目录，已回滚至旧版本")
                }
                throw IllegalStateException(
                    "无法激活已解压的 Linux rootfs 目录，且回滚恢复失败；可恢复备份已保留在: ${backupDir.absolutePath}",
                )
            }
            throw IllegalStateException("无法激活已解压的 Linux rootfs 目录")
        }

        if (hasRecoverableBackup && ops.lstatTypeBits(backupDir) != null) {
            val deletedBackup = deleteRecursivelySafe(backupDir)
            if (!deletedBackup || ops.lstatTypeBits(backupDir) != null) {
                ops.logWarn("新 rootfs 已激活，但清理过期备份目录失败: ${backupDir.absolutePath}")
            }
        }
    }

    /**
     * 在写锁内彻底清理 finalDir 与 backupDir，并检查两者的删除结果；
     * 先清理 finalDir 再清理 backupDir，避免在 finalDir 删除失败时过早销毁潜在可恢复副本。
     */
    fun resetRootfs(finalDir: File, backupDir: File) {
        if (ops.lstatTypeBits(finalDir) != null) {
            val deletedFinal = deleteRecursivelySafe(finalDir)
            if (!deletedFinal || ops.lstatTypeBits(finalDir) != null) {
                throw IOException("无法彻底清理 Linux rootfs 目录: ${finalDir.absolutePath}")
            }
        }
        if (ops.lstatTypeBits(backupDir) != null) {
            val deletedBackup = deleteRecursivelySafe(backupDir)
            if (!deletedBackup || ops.lstatTypeBits(backupDir) != null) {
                throw IOException("无法彻底清理 Linux rootfs 备份目录: ${backupDir.absolutePath}")
            }
        }
    }
}
