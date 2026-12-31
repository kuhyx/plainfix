package com.kuhy.plainfix

import android.content.Intent
import android.content.pm.PackageManager
import android.provider.MediaStore

/**
 * Photos and videos through kuhy's own camera (`foss-phone-suite/camera`). Since Android 11 a request that names no app
 * reaches preinstalled cameras only, and his Google Camera is off: image_picker found "no camera".
 */
object Camera {
    private const val OWN = "com.kuhy.camera"
    private val ASKS = setOf(MediaStore.ACTION_IMAGE_CAPTURE, MediaStore.ACTION_VIDEO_CAPTURE)

    /** [intent], sent to his camera when it asks for a photo or video and that app is there; else unchanged. */
    fun aim(intent: Intent, packages: PackageManager): Intent {
        if (intent.action !in ASKS || intent.`package` != null) return intent
        val own = Intent(intent).setPackage(OWN)
        return if (own.resolveActivity(packages) == null) intent else own
    }
}
