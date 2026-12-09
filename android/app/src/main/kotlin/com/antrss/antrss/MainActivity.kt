package com.antrss.antrss

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 接收系统「用其他应用打开」传来的链接（例如微信文章）。
 *
 * 冷启动时由 Dart 侧调用 `initialLink` 主动拉取；应用已在运行时，
 * [onNewIntent] 通过 `onLink` 把链接推送给 Dart。
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var pendingLink: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL,
        ).also { methodChannel ->
            methodChannel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "initialLink" -> {
                        val link = pendingLink ?: viewLink(intent)
                        pendingLink = null
                        result.success(link)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = viewLink(intent)
        if (link == null) {
            return
        }
        val methodChannel = channel
        if (methodChannel == null) {
            pendingLink = link
        } else {
            methodChannel.invokeMethod("onLink", link)
        }
    }

    private fun viewLink(intent: Intent?): String? {
        if (intent == null || intent.action != Intent.ACTION_VIEW) {
            return null
        }
        val data = intent.dataString
        return if (data.isNullOrBlank()) null else data
    }

    companion object {
        private const val CHANNEL = "antrss/intents"
    }
}
