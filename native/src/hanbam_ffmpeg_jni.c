#include "hanbam_ffmpeg_bridge.h"

#include <jni.h>
#include <stddef.h>

JNIEXPORT jstring JNICALL
Java_com_fastutle_hanbamplayer_player_NativeFFmpegBridge_nativeFormatAudioBadge(
    JNIEnv *env,
    jobject thiz,
    jstring codec_name
) {
    (void)thiz;
    if (codec_name == NULL) {
        return (*env)->NewStringUTF(env, "UNKNOWN");
    }
    const char *raw = (*env)->GetStringUTFChars(env, codec_name, NULL);
    if (raw == NULL) {
        return NULL;
    }
    const char *badge = hb_format_audio_badge(raw);
    (*env)->ReleaseStringUTFChars(env, codec_name, raw);
    return (*env)->NewStringUTF(env, badge);
}

JNIEXPORT jstring JNICALL
Java_com_fastutle_hanbamplayer_player_NativeFFmpegBridge_nativeDefaultDemuxerOpts(
    JNIEnv *env,
    jobject thiz,
    jint profile_kind
) {
    (void)thiz;
    hb_stream_buffer_profile_t profile =
        hb_default_network_stream_profile((hb_network_profile_kind_t)profile_kind);
    char buf[512];
    if (hb_format_ffmpeg_demuxer_opts(&profile, buf, sizeof(buf)) != HB_OK) {
        return NULL;
    }
    return (*env)->NewStringUTF(env, buf);
}

JNIEXPORT jstring JNICALL
Java_com_fastutle_hanbamplayer_player_NativeFFmpegBridge_nativeRuntimeInfo(
    JNIEnv *env,
    jobject thiz
) {
    (void)thiz;
    char buf[512];
    if (hb_ffmpeg_runtime_info(buf, sizeof(buf)) != HB_OK) {
        return NULL;
    }
    return (*env)->NewStringUTF(env, buf);
}
