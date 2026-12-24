package com.fastutle.hanbamplayer.player

import java.io.File

data class MediaStreamProbe(
    val durationMs: Long,
    val videoWidth: Int,
    val videoHeight: Int,
    val audioSampleRate: Int,
    val audioChannels: Int,
    val requiresHwVideoDecoder: Boolean,
    val requiresHwAudioDecoder: Boolean,
    val videoCodec: String,
    val audioCodec: String,
    val audioBadge: String
)

data class StreamBufferPreset(
    val profileKind: Int,
    val probesizeBytes: Long,
    val analyzedurationUs: Long,
    val rwTimeoutUs: Long,
    val reconnectEnabled: Boolean,
    val rangePrefetchBytes: Long,
    val seekPrefetchWindowBytes: Long,
    val maxRingBufferBytes: Long,
    val rawOptions: String
)

sealed interface PcmWindowResult {
    data class Samples(val pcm16kMono: ShortArray) : PcmWindowResult
    data object RequiresHardwareDecoder : PcmWindowResult
    data object EndOfStream : PcmWindowResult
    data class Error(val code: Int) : PcmWindowResult
}

/**
 * JNI wrapper to dynamically linked `libhanbam_bridge` + canonical LGPL v2.1 FFmpeg libraries
 * (`libavutil.so`, `libswresample.so`, `libswscale.so`, `libavcodec.so`, `libavformat.so`).
 */
object NativeFFmpegBridge {
    const val NET_LOCAL = 0
    const val NET_LAN_SMB = 1
    const val NET_WAN_WEBDAV = 2

    private const val HB_OK = 0
    private const val HB_EOF = 1
    private const val HB_ERR_UNSUPPORTED_CODEC = -2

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

    fun streamProfilePreset(profileKind: Int): StreamBufferPreset? {
        val raw = defaultDemuxerOpts(profileKind) ?: return null
        val map = HashMap<String, Long>()
        for (pair in raw.split(';')) {
            val idx = pair.indexOf('=')
            if (idx > 0) {
                val key = pair.substring(0, idx)
                val value = pair.substring(idx + 1).toLongOrNull()
                if (value != null) {
                    map[key] = value
                }
            }
        }
        return StreamBufferPreset(
            profileKind = profileKind,
            probesizeBytes = map["probesize"] ?: 524_288L,
            analyzedurationUs = map["analyzeduration"] ?: 500_000L,
            rwTimeoutUs = map["rw_timeout"] ?: 2_000_000L,
            reconnectEnabled = (map["reconnect"] ?: 0L) != 0L,
            rangePrefetchBytes = map["range_prefetch_bytes"] ?: 262_144L,
            seekPrefetchWindowBytes = map["seek_prefetch_window_bytes"] ?: 524_288L,
            maxRingBufferBytes = map["max_ring_buffer_bytes"] ?: (4L * 1024L * 1024L),
            rawOptions = raw
        )
    }

    fun probeMedia(uri: String, profileKind: Int = NET_LOCAL): MediaStreamProbe? {
        if (!ensureLoaded()) return null
        val json = nativeProbeMediaUriJson(uri, profileKind) ?: return null
        return parseProbeJson(json)
    }

    fun decodeMediaPcm16kWindow(uri: String, startMs: Long, durationMs: Int): PcmWindowResult {
        if (!ensureLoaded()) return PcmWindowResult.Error(HB_ERR_UNSUPPORTED_CODEC)
        val statusOut = IntArray(1)
        val samples = nativeDecodeMediaPcm16kWindow(uri, startMs, durationMs, statusOut)
        return when (statusOut[0]) {
            HB_OK -> PcmWindowResult.Samples(samples ?: ShortArray(0))
            HB_EOF -> PcmWindowResult.EndOfStream
            HB_ERR_UNSUPPORTED_CODEC -> PcmWindowResult.RequiresHardwareDecoder
            else -> PcmWindowResult.Error(statusOut[0])
        }
    }

    fun resampleF32ToPcm16kMono(
        interleavedSamples: FloatArray,
        sampleRate: Int,
        channels: Int
    ): ShortArray? =
        if (ensureLoaded()) nativeResampleF32ToPcm16kMono(interleavedSamples, sampleRate, channels) else null

    private fun parseProbeJson(json: String): MediaStreamProbe? {
        fun longField(key: String): Long =
            Regex("\"$key\"\\s*:\\s*(-?\\d+)").find(json)?.groupValues?.get(1)?.toLongOrNull() ?: 0L

        fun strField(key: String): String =
            Regex("\"$key\"\\s*:\\s*\"([^\"]*)\"").find(json)?.groupValues?.get(1) ?: ""

        if (!json.contains("\"duration_ms\"")) return null
        return MediaStreamProbe(
            durationMs = longField("duration_ms"),
            videoWidth = longField("video_width").toInt(),
            videoHeight = longField("video_height").toInt(),
            audioSampleRate = longField("audio_sample_rate").toInt(),
            audioChannels = longField("audio_channels").toInt(),
            requiresHwVideoDecoder = longField("requires_hw_video_decoder") != 0L,
            requiresHwAudioDecoder = longField("requires_hw_audio_decoder") != 0L,
            videoCodec = strField("video_codec"),
            audioCodec = strField("audio_codec"),
            audioBadge = strField("audio_badge")
        )
    }

    @JvmStatic private external fun nativeFormatAudioBadge(codecName: String): String?
    @JvmStatic private external fun nativeDefaultDemuxerOpts(profileKind: Int): String?
    @JvmStatic private external fun nativeRuntimeInfo(): String?
    @JvmStatic private external fun nativeProbeMediaUriJson(mediaUri: String, profileKind: Int): String?
    @JvmStatic private external fun nativeDecodeMediaPcm16kWindow(
        mediaUri: String,
        startMs: Long,
        durationMs: Int,
        outStatus: IntArray
    ): ShortArray?
    @JvmStatic private external fun nativeResampleF32ToPcm16kMono(
        inSamples: FloatArray,
        sampleRate: Int,
        channels: Int
    ): ShortArray?
}
