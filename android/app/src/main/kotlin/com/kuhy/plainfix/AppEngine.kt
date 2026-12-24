package com.kuhy.plainfix

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * The one engine that runs the Dart code. It belongs to the app and not to the
 * screen, so files go on to the PC when the screen is closed, and right after
 * an update, when there is no screen yet.
 */
object AppEngine {
    private var engine: FlutterEngine? = null

    fun get(context: Context): FlutterEngine = engine ?: start(context.applicationContext)

    private fun start(app: Context): FlutterEngine {
        val new = FlutterEngine(app)
        engine = new
        // lib/app/stay_awake.dart calls this.
        MethodChannel(new.dartExecutor.binaryMessenger, "plainfix/send")
            .setMethodCallHandler { call, result ->
                SendService.set(app, call.method == "start")
                result.success(null)
            }
        new.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        return new
    }
}
