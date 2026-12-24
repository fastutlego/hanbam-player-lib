package com.fastutle.hanbamplayer.player

import java.io.File

/**
 * JNI wrapper to dynamically linked `libhanbam_bridge` + canonical LGPL v2.1 FFmpeg libraries
 * (`libavutil.so`, `libswresample.so`, `libswscale.so`, `libavcodec.so`, `libavformat.so`).
 */
object NativeFFmpegBridge {
    const val NET_LOCAL = 0
    const val NET_LAN_SMB = 1
    const val NET_WAN_WEBDAV = 2

    @Volatile
    private var loaded: Boolean = false

    val isAvailable: Boolean
        get() {
            ensureLoaded()
            return loaded
        }

    @Synchronized
    fun ensureLoaded(): Boolean {
        if (loaded) return true
        val androidLoaded = runCatching {
            NativeFFmpegLoader.mediaRuntimeLoadOrder.forEach(System::loadLibrary)
            true
        }.getOrDefault(false)
        if (androidLoaded) {
            loaded = true
            return true
        }

        // Never fall back to relative working-directory paths on Android runtime devices (CWE-426).
        val vmName = System.getProperty("java.vm.name").orEmpty()
        val vendor = System.getProperty("java.vendor").orEmpty()
        if (vmName.contains("Dalvik", ignoreCase = true) || vendor.contains("Android", ignoreCase = true)) {
            return false
        }

        // Host JVM fallback (macOS/Linux JUnit) loading dynamically linked FFmpeg + bridge dylibs
        val hostDir = findHostNativeDir() ?: return false
        val ext = if (System.getProperty("os.name").orEmpty().lowercase().contains("mac")) "dylib" else "so"
        val hostOrder = listOf(
            "libavutil.$ext",
            "libswresample.$ext",
            "libswscale.$ext",
            "libavcodec.$ext",
            "libavformat.$ext",
            "libhanbam_bridge.$ext"
        )
        return runCatching {
            for (name in hostOrder) {
                val f = File(hostDir, name)
                if (f.isFile) {
                    System.load(f.canonicalPath)
                }
            }
            loaded = true
            true
        }.getOrDefault(false)
    }

    private fun findHostNativeDir(): File? {
        val candidates = listOf(
            File("../../native/out/macos-arm64"),
            File("../native/out/macos-arm64"),
            File("native/out/macos-arm64")
        )
        return candidates.firstOrNull { File(it, "libhanbam_bridge.dylib").isFile }?.canonicalFile
    }

    fun formatAudioBadge(codecName: String): String? =
        if (ensureLoaded()) nativeFormatAudioBadge(codecName) else null

    fun defaultDemuxerOpts(profileKind: Int): String? =
        if (ensureLoaded()) nativeDefaultDemuxerOpts(profileKind) else null

    fun runtimeInfo(): String? =
        if (ensureLoaded()) nativeRuntimeInfo() else null

    @JvmStatic private external fun nativeFormatAudioBadge(codecName: String): String?
    @JvmStatic private external fun nativeDefaultDemuxerOpts(profileKind: Int): String?
    @JvmStatic private external fun nativeRuntimeInfo(): String?
}
