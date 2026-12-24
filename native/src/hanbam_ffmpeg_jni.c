#include "hanbam_ffmpeg_bridge.h"

#include <jni.h>
#include <stddef.h>
#include <stdlib.h>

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

JNIEXPORT jstring JNICALL
Java_com_fastutle_hanbamplayer_player_NativeFFmpegBridge_nativeProbeMediaUriJson(
    JNIEnv *env,
    jobject thiz,
    jstring media_uri,
    jint profile_kind
) {
    (void)thiz;
    if (media_uri == NULL) {
        return NULL;
    }
    const char *raw_uri = (*env)->GetStringUTFChars(env, media_uri, NULL);
    if (raw_uri == NULL) {
        return NULL;
    }
    char json_buf[512];
    hb_status_t st = hb_probe_media_uri_json(
        raw_uri,
        (hb_network_profile_kind_t)profile_kind,
        json_buf,
        sizeof(json_buf)
    );
    (*env)->ReleaseStringUTFChars(env, media_uri, raw_uri);
    if (st != HB_OK) {
        return NULL;
    }
    return (*env)->NewStringUTF(env, json_buf);
}

JNIEXPORT jshortArray JNICALL
Java_com_fastutle_hanbamplayer_player_NativeFFmpegBridge_nativeDecodeMediaPcm16kWindow(
    JNIEnv *env,
    jobject thiz,
    jstring media_uri,
    jlong start_ms,
    jint duration_ms,
    jintArray out_status
) {
    (void)thiz;
    jint status_code = (jint)HB_ERR_INVALID_ARG;
    if (media_uri == NULL || start_ms < 0 || duration_ms <= 0) {
        if (out_status != NULL && (*env)->GetArrayLength(env, out_status) >= 1) {
            (*env)->SetIntArrayRegion(env, out_status, 0, 1, &status_code);
        }
        return NULL;
    }

    uint64_t cap_u64 = ((uint64_t)(uint32_t)duration_ms * (uint64_t)HB_PCM_TARGET_SAMPLE_RATE) / 1000ULL;
    if (cap_u64 == 0U) {
        cap_u64 = 1U;
    }
    if (cap_u64 * (uint64_t)HB_PCM_S16LE_BYTES_PER_SAMPLE > (uint64_t)HB_PCM_DEFAULT_MEMORY_BUDGET_BYTES) {
        status_code = (jint)HB_ERR_MEMORY_LIMIT;
        if (out_status != NULL && (*env)->GetArrayLength(env, out_status) >= 1) {
            (*env)->SetIntArrayRegion(env, out_status, 0, 1, &status_code);
        }
        return NULL;
    }

    const char *raw_uri = (*env)->GetStringUTFChars(env, media_uri, NULL);
    if (raw_uri == NULL) {
        return NULL;
    }

    size_t cap = (size_t)cap_u64;
    int16_t *pcm = (int16_t *)malloc(cap * sizeof(int16_t));
    if (pcm == NULL) {
        (*env)->ReleaseStringUTFChars(env, media_uri, raw_uri);
        status_code = (jint)HB_ERR_MEMORY_LIMIT;
        if (out_status != NULL && (*env)->GetArrayLength(env, out_status) >= 1) {
            (*env)->SetIntArrayRegion(env, out_status, 0, 1, &status_code);
        }
        return NULL;
    }

    size_t written = 0U;
    hb_status_t st = hb_decode_media_pcm16k_window(
        raw_uri,
        (int64_t)start_ms,
        (uint32_t)duration_ms,
        pcm,
        cap,
        &written
    );
    (*env)->ReleaseStringUTFChars(env, media_uri, raw_uri);
    status_code = (jint)st;
    if (out_status != NULL && (*env)->GetArrayLength(env, out_status) >= 1) {
        (*env)->SetIntArrayRegion(env, out_status, 0, 1, &status_code);
    }

    jshortArray result = NULL;
    if (st == HB_OK && written > 0U) {
        result = (*env)->NewShortArray(env, (jsize)written);
        if (result != NULL) {
            (*env)->SetShortArrayRegion(env, result, 0, (jsize)written, (const jshort *)pcm);
        }
    }
    free(pcm);
    return result;
}

JNIEXPORT jshortArray JNICALL
Java_com_fastutle_hanbamplayer_player_NativeFFmpegBridge_nativeResampleF32ToPcm16kMono(
    JNIEnv *env,
    jobject thiz,
    jfloatArray in_samples,
    jint sample_rate,
    jint channels
) {
    (void)thiz;
    if (in_samples == NULL || sample_rate <= 0 || channels <= 0) {
        return NULL;
    }
    jsize total_floats = (*env)->GetArrayLength(env, in_samples);
    if (total_floats <= 0) {
        return (*env)->NewShortArray(env, 0);
    }
    size_t in_frames = (size_t)total_floats / (size_t)channels;
    if (in_frames == 0U) {
        return (*env)->NewShortArray(env, 0);
    }

    uint64_t out_cap_u64 = ((uint64_t)in_frames * (uint64_t)HB_PCM_TARGET_SAMPLE_RATE) / (uint64_t)sample_rate + 16ULL;
    if (out_cap_u64 * (uint64_t)HB_PCM_S16LE_BYTES_PER_SAMPLE > (uint64_t)HB_PCM_DEFAULT_MEMORY_BUDGET_BYTES) {
        return NULL;
    }

    jfloat *src = (*env)->GetFloatArrayElements(env, in_samples, NULL);
    if (src == NULL) {
        return NULL;
    }

    int16_t *dst = (int16_t *)malloc((size_t)out_cap_u64 * sizeof(int16_t));
    if (dst == NULL) {
        (*env)->ReleaseFloatArrayElements(env, in_samples, src, JNI_ABORT);
        return NULL;
    }

    hb_pcm_extract_config_t cfg = hb_pcm_config_default_16k_mono(10000U);
    size_t written = 0U;
    hb_status_t st = hb_extract_pcm16k_mono_chunk(
        &cfg,
        (const float *)src,
        in_frames,
        (int32_t)sample_rate,
        (int32_t)channels,
        dst,
        (size_t)out_cap_u64,
        &written
    );
    (*env)->ReleaseFloatArrayElements(env, in_samples, src, JNI_ABORT);

    jshortArray out = NULL;
    if (st == HB_OK) {
        out = (*env)->NewShortArray(env, (jsize)written);
        if (out != NULL && written > 0U) {
            (*env)->SetShortArrayRegion(env, out, 0, (jsize)written, (const jshort *)dst);
        }
    }
    free(dst);
    return out;
}
