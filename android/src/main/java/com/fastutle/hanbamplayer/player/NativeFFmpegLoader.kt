package com.fastutle.hanbamplayer.player

/**
 * Declares canonical LGPL v2.1 dynamic FFmpeg shared libraries preserving original names.
 */
object NativeFFmpegLoader {
    val canonicalLibraryFiles: List<String> = listOf(
        "libavutil.so",
        "libswresample.so",
        "libavcodec.so",
        "libavformat.so"
    )

    val loadOrder: List<String> = listOf(
        "avutil",
        "swresample",
        "avcodec",
        "avformat",
        "hanbam_bridge"
    )

    fun loadAll(loader: (String) -> Unit = System::loadLibrary) {
        loadOrder.forEach(loader)
    }

    val mediaRuntimeLoadOrder: List<String> = listOf(
        "avutil",
        "swresample",
        "swscale",
        "avcodec",
        "avformat",
        "hanbam_bridge"
    )

    fun loadRuntimeStack(
        extraLibraries: List<String> = emptyList(),
        loader: (String) -> Unit = System::loadLibrary
    ): List<String> {
        val loaded = mutableListOf<String>()
        for (lib in mediaRuntimeLoadOrder + extraLibraries) {
            runCatching {
                loader(lib)
                loaded.add(lib)
            }
        }
        return loaded
    }
}
