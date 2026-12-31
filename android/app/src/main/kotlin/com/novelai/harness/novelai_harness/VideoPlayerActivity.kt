package com.novelai.harness.novelai_harness

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.MediaController
import android.widget.TextView
import android.widget.Toast
import android.widget.VideoView
import androidx.core.content.FileProvider
import java.io.File

/**
 * 轻量级原生全屏视频播放器（零三方依赖，硬件解码 MP4/MOV/WebM）。
 *
 * 支持应用内直接播放、拖动进度条、暂停/恢复，以及一键调用外部系统播放器打开。
 */
class VideoPlayerActivity : Activity() {
    companion object {
        const val EXTRA_FILE_PATH = "file_path"
        const val EXTRA_TITLE = "title"
    }

    private var videoView: VideoView? = null
    private var lastPositionMs: Int = 0
    private var sourceFile: File? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val filePath = intent.getStringExtra(EXTRA_FILE_PATH).orEmpty()
        val file = File(filePath)
        if (filePath.isBlank() || !file.isFile) {
            Toast.makeText(this, "视频文件不存在", Toast.LENGTH_SHORT).show()
            finish()
            return
        }
        sourceFile = file
        val title = intent.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() } ?: file.name

        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            fitsSystemWindows = true
        }

        val player = VideoView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
                Gravity.CENTER,
            )
        }
        videoView = player
        root.addView(player)

        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(0x99000000.toInt())
            val hPad = dp(12)
            val vPad = dp(10)
            setPadding(hPad, vPad, hPad, vPad)
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.TOP,
            )
        }

        val titleView = TextView(this).apply {
            text = title
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            maxLines = 1
            layoutParams = LinearLayout.LayoutParams(
                0,
                LinearLayout.LayoutParams.WRAP_CONTENT,
                1f,
            )
        }
        topBar.addView(titleView)

        val externalBtn = buildPillButton("外部打开") {
            openWithExternalPlayer(file)
        }
        topBar.addView(externalBtn)

        val spacer = View(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(8), 1)
        }
        topBar.addView(spacer)

        val closeBtn = buildPillButton("关闭") {
            finish()
        }
        topBar.addView(closeBtn)

        root.addView(topBar)
        setContentView(root)

        val controller = MediaController(this)
        controller.setAnchorView(player)
        player.setMediaController(controller)

        val contentUri =
            try {
                FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            } catch (_: Exception) {
                Uri.fromFile(file)
            }
        player.setVideoURI(contentUri)
        player.setOnPreparedListener { mp ->
            mp.isLooping = true
            if (lastPositionMs > 0) {
                player.seekTo(lastPositionMs)
            }
            player.start()
        }
        player.setOnErrorListener { _, _, _ ->
            Toast.makeText(this, "内置播放器无法解码，尝试调用外部播放器", Toast.LENGTH_SHORT).show()
            openWithExternalPlayer(file)
            true
        }
    }

    private fun buildPillButton(label: String, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            val hPad = dp(12)
            val vPad = dp(6)
            setPadding(hPad, vPad, hPad, vPad)
            background = GradientDrawable().apply {
                setColor(0x66FFFFFF)
                cornerRadius = dp(16).toFloat()
            }
            setOnClickListener { onClick() }
        }
    }

    private fun openWithExternalPlayer(file: File) {
        try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, mimeForVideo(file.name))
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(viewIntent, file.name))
        } catch (e: Exception) {
            Toast.makeText(this, "打开失败: ${e.message}", Toast.LENGTH_SHORT).show()
        }
    }

    private fun mimeForVideo(name: String): String {
        return when (name.substringAfterLast('.', "").lowercase()) {
            "mp4", "m4v" -> "video/mp4"
            "webm" -> "video/webm"
            "mov" -> "video/quicktime"
            "mkv" -> "video/x-matroska"
            "avi" -> "video/x-msvideo"
            else -> "video/*"
        }
    }

    private fun dp(value: Int): Int =
        TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            resources.displayMetrics,
        ).toInt()

    override fun onPause() {
        videoView?.let {
            lastPositionMs = it.currentPosition
            it.pause()
        }
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        videoView?.let {
            if (lastPositionMs > 0) {
                it.seekTo(lastPositionMs)
            }
            it.start()
        }
    }

    override fun onDestroy() {
        videoView?.stopPlayback()
        videoView = null
        sourceFile = null
        super.onDestroy()
    }
}
