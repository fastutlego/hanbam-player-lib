package com.fastutle.hanbamplayer.player

/**
 * Maps raw audio codec identifiers to strictly technical, trademark-free labels.
 */
object CodecBadgeFormatter {
    fun format(codecIdentifier: String): String =
        when (codecIdentifier.trim().lowercase()) {
            "ac3" -> "AC3"
            "eac3", "ec-3" -> "EAC3"
            "pcm", "pcm_s16le", "pcm_s24le", "pcm_f32le" -> "PCM"
            "flac" -> "FLAC"
            "opus" -> "OPUS"
            "vorbis" -> "VORBIS"
            else -> "HW_DECODE"
        }
}
