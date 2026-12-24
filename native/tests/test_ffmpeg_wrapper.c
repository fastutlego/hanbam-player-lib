#include "hanbam_ffmpeg_bridge.h"

#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    assert(strcmp(hb_format_audio_badge("ac3"), "AC3") == 0);
    assert(strcmp(hb_format_audio_badge("EAC3"), "EAC3") == 0);
    assert(strcmp(hb_format_audio_badge("pcm_s16le"), "PCM") == 0);
    assert(strcmp(hb_format_audio_badge("flac"), "FLAC") == 0);
    assert(strcmp(hb_format_audio_badge("opus"), "OPUS") == 0);
    assert(strcmp(hb_format_audio_badge("dca"), "HW_PASSTHROUGH_ONLY") == 0);

    size_t lib_count = 0;
    const char *const *libs = hb_required_dynamic_libs(&lib_count);
    assert(lib_count == 5U);
    assert(strcmp(libs[0], "libavutil") == 0);
    assert(strcmp(libs[4], "libavformat") == 0);

    hb_pcm_extract_config_t cfg = hb_pcm_config_default_16k_mono(1000U);
    assert(hb_pcm_validate_config(&cfg) == HB_OK);

    float stereo_48k[96];
    for (size_t i = 0; i < 48; i++) {
        stereo_48k[i * 2] = 0.5f;
        stereo_48k[i * 2 + 1] = 0.5f;
    }
    int16_t out_s16[32];
    size_t written = 0;
    assert(hb_extract_pcm16k_mono_chunk(&cfg, stereo_48k, 48U, 48000, 2, out_s16, 32U, &written) == HB_OK);
    assert(written == 16U);

    hb_stream_buffer_profile_t wan = hb_default_network_stream_profile(HB_NET_WAN_WEBDAV);
    char opts[512];
    assert(hb_format_ffmpeg_demuxer_opts(&wan, opts, sizeof(opts)) == HB_OK);
    assert(strstr(opts, "reconnect=1") != NULL);

    char runtime[512];
    assert(hb_ffmpeg_runtime_info(runtime, sizeof(runtime)) == HB_OK);
    assert(strstr(runtime, "lgpl=v2.1") != NULL);

    /* Security checks: reject CRLF injection, unsafe protocols, inline credentials, and query tokens. */
    hb_stream_probe_t probe;
    assert(hb_probe_media_uri("https://example.com/v.mp4\r\nX-Injected: 1", HB_NET_WAN_WEBDAV, &probe) == HB_ERR_INVALID_ARG);
    assert(hb_probe_media_uri("tcp://127.0.0.1:9000", HB_NET_WAN_WEBDAV, &probe) == HB_ERR_INVALID_ARG);
    assert(hb_probe_media_uri("https://alice:secret@example.com/v.mp4", HB_NET_WAN_WEBDAV, &probe) == HB_ERR_INVALID_ARG);
    assert(hb_probe_media_uri("https://example.com/v.mp4?access_token=abc", HB_NET_WAN_WEBDAV, &probe) == HB_ERR_INVALID_ARG);

    char probe_json[512];
    assert(hb_probe_media_uri_json("tcp://127.0.0.1:9000", HB_NET_LOCAL, probe_json, sizeof(probe_json)) == HB_ERR_INVALID_ARG);

    int16_t win_buf[160];
    size_t win_written = 0;
    assert(hb_decode_media_pcm16k_window("https://alice:pw@example.com/a.mp4", 0, 10, win_buf, 160U, &win_written) == HB_ERR_INVALID_ARG);
    assert(hb_decode_media_pcm16k_window("/nonexistent.wav", 0, 10, win_buf, 160U, &win_written) == HB_ERR_UNSUPPORTED_CODEC);

    printf("All hanbam-player-lib C11 FFmpeg wrapper & security tests passed.\n");
    return 0;
}
