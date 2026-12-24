#include "hanbam_ffmpeg_bridge.h"

#include <ctype.h>
#include <inttypes.h>
#include <limits.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static const char *const kCanonicalLibs[] = {
    "libavutil",
    "libswresample",
    "libswscale",
    "libavcodec",
    "libavformat",
};

static int equals_ci(const char *a, const char *b) {
    if (a == NULL || b == NULL) {
        return 0;
    }
    while (*a != '\0' && *b != '\0') {
        if (tolower((unsigned char)*a) != tolower((unsigned char)*b)) {
            return 0;
        }
        a++;
        b++;
    }
    return *a == '\0' && *b == '\0';
}

const char *hb_format_audio_badge(const char *codec_name) {
    if (codec_name == NULL || codec_name[0] == '\0') {
        return "UNKNOWN";
    }
    if (equals_ci(codec_name, "ac3")) {
        return "AC3";
    }
    if (equals_ci(codec_name, "eac3") || equals_ci(codec_name, "ec-3")) {
        return "EAC3";
    }
    if (equals_ci(codec_name, "flac")) {
        return "FLAC";
    }
    if (equals_ci(codec_name, "opus")) {
        return "OPUS";
    }
    if (equals_ci(codec_name, "vorbis")) {
        return "VORBIS";
    }
    if (equals_ci(codec_name, "pcm_s16le") || equals_ci(codec_name, "pcm_s24le") ||
        equals_ci(codec_name, "pcm_f32le") || equals_ci(codec_name, "pcm")) {
        return "PCM";
    }
    if (equals_ci(codec_name, "aac") || equals_ci(codec_name, "truehd") ||
        equals_ci(codec_name, "mlp") || equals_ci(codec_name, "dca")) {
        return "HW_PASSTHROUGH_ONLY";
    }
    return "UNKNOWN";
}

const char *const *hb_required_dynamic_libs(size_t *count) {
    if (count != NULL) {
        *count = sizeof(kCanonicalLibs) / sizeof(kCanonicalLibs[0]);
    }
    return kCanonicalLibs;
}

static int compute_target_16k_frames(size_t in_frames, int32_t in_sample_rate, size_t *out_frames) {
    if (in_sample_rate <= 0 || out_frames == NULL) {
        return 0;
    }
    uint64_t frames_u64 = (uint64_t)in_frames;
    uint64_t target_rate = (uint64_t)HB_PCM_TARGET_SAMPLE_RATE;
    if (frames_u64 > UINT64_MAX / target_rate) {
        return 0;
    }
    uint64_t scaled = (frames_u64 * target_rate) / (uint64_t)in_sample_rate;
    if (scaled > (uint64_t)SIZE_MAX) {
        return 0;
    }
    *out_frames = (size_t)scaled;
    return 1;
}

static float mix_frame_to_mono(const float *in_samples, size_t frame_idx, int32_t in_channels) {
    const float *frame = in_samples + (frame_idx * (size_t)in_channels);
    float sum = 0.0f;
    for (int32_t ch = 0; ch < in_channels; ch++) {
        sum += frame[ch];
    }
    return sum / (float)in_channels;
}

static int16_t clamp_f32_to_s16(float sample) {
    if (sample != sample) {
        return 0;
    }
    if (sample >= 1.0f) {
        return INT16_MAX;
    }
    if (sample <= -1.0f) {
        return INT16_MIN;
    }
    long rounded = lroundf(sample * 32767.0f);
    if (rounded > INT16_MAX) {
        return INT16_MAX;
    }
    if (rounded < INT16_MIN) {
        return INT16_MIN;
    }
    return (int16_t)rounded;
}

hb_pcm_extract_config_t hb_pcm_config_default_16k_mono(uint32_t chunk_duration_ms) {
    hb_pcm_extract_config_t cfg;
    cfg.target_sample_rate = HB_PCM_TARGET_SAMPLE_RATE;
    cfg.target_channels = HB_PCM_TARGET_CHANNELS;
    cfg.bytes_per_sample = HB_PCM_S16LE_BYTES_PER_SAMPLE;
    cfg.chunk_duration_ms = chunk_duration_ms;
    cfg.max_memory_budget_bytes = HB_PCM_DEFAULT_MEMORY_BUDGET_BYTES;
    return cfg;
}

hb_status_t hb_pcm_validate_config(const hb_pcm_extract_config_t *cfg) {
    if (cfg == NULL) {
        return HB_ERR_INVALID_ARG;
    }
    if (cfg->target_sample_rate != HB_PCM_TARGET_SAMPLE_RATE ||
        cfg->target_channels != HB_PCM_TARGET_CHANNELS ||
        cfg->bytes_per_sample != HB_PCM_S16LE_BYTES_PER_SAMPLE ||
        cfg->chunk_duration_ms == 0U ||
        cfg->max_memory_budget_bytes == 0U) {
        return HB_ERR_INVALID_ARG;
    }

    uint64_t bytes_per_sec = (uint64_t)cfg->target_sample_rate *
                             (uint64_t)cfg->target_channels *
                             (uint64_t)cfg->bytes_per_sample;
    uint64_t chunk_bytes = (bytes_per_sec * (uint64_t)cfg->chunk_duration_ms + 999ULL) / 1000ULL;
    if (chunk_bytes > (uint64_t)cfg->max_memory_budget_bytes) {
        return HB_ERR_MEMORY_LIMIT;
    }
    return HB_OK;
}

hb_status_t hb_resample_f32_to_s16le_16k_mono(
    const float *in_samples,
    size_t in_frames,
    int32_t in_sample_rate,
    int32_t in_channels,
    int16_t *out_s16,
    size_t out_capacity_samples,
    size_t *out_written_samples
) {
    if (out_written_samples != NULL) {
        *out_written_samples = 0;
    }
    if (in_sample_rate <= 0 || in_channels <= 0) {
        return HB_ERR_INVALID_ARG;
    }
    if (in_frames == 0U) {
        return HB_OK;
    }
    if (in_samples == NULL || out_s16 == NULL) {
        return HB_ERR_INVALID_ARG;
    }
    if (in_frames > SIZE_MAX / (size_t)in_channels) {
        return HB_ERR_MEMORY_LIMIT;
    }

    size_t out_frames = 0;
    if (!compute_target_16k_frames(in_frames, in_sample_rate, &out_frames)) {
        return HB_ERR_MEMORY_LIMIT;
    }
    if (out_frames > out_capacity_samples) {
        return HB_ERR_BUFFER_TOO_SMALL;
    }

    if (out_frames > 0U) {
        const double ratio = (double)in_sample_rate / (double)HB_PCM_TARGET_SAMPLE_RATE;
        for (size_t i = 0; i < out_frames; i++) {
            double src_pos = (double)i * ratio;
            size_t idx0 = (size_t)src_pos;
            if (idx0 >= in_frames) {
                idx0 = in_frames - 1U;
            }
            size_t idx1 = (idx0 + 1U < in_frames) ? (idx0 + 1U) : idx0;
            double frac = src_pos - (double)idx0;
            if (frac < 0.0) {
                frac = 0.0;
            } else if (frac > 1.0) {
                frac = 1.0;
            }
            float s0 = mix_frame_to_mono(in_samples, idx0, in_channels);
            float s1 = mix_frame_to_mono(in_samples, idx1, in_channels);
            float interp = (float)((double)s0 + ((double)s1 - (double)s0) * frac);
            out_s16[i] = clamp_f32_to_s16(interp);
        }
    }

    if (out_written_samples != NULL) {
        *out_written_samples = out_frames;
    }
    return HB_OK;
}

hb_status_t hb_extract_pcm16k_mono_chunk(
    const hb_pcm_extract_config_t *cfg,
    const float *src_interleaved_f32,
    size_t src_frames,
    int32_t src_rate,
    int32_t src_channels,
    int16_t *out_s16le,
    size_t out_capacity_samples,
    size_t *out_written_samples
) {
    if (out_written_samples != NULL) {
        *out_written_samples = 0;
    }

    hb_status_t cfg_status = hb_pcm_validate_config(cfg);
    if (cfg_status != HB_OK) {
        return cfg_status;
    }
    if (src_rate <= 0 || src_channels <= 0) {
        return HB_ERR_INVALID_ARG;
    }
    if (src_frames == 0U) {
        return HB_EOF;
    }
    if (src_interleaved_f32 == NULL || out_s16le == NULL) {
        return HB_ERR_INVALID_ARG;
    }

    size_t expected_out_frames = 0;
    if (!compute_target_16k_frames(src_frames, src_rate, &expected_out_frames)) {
        return HB_ERR_MEMORY_LIMIT;
    }
    uint64_t required_out_bytes = (uint64_t)expected_out_frames * (uint64_t)cfg->bytes_per_sample;
    if (required_out_bytes > (uint64_t)cfg->max_memory_budget_bytes) {
        return HB_ERR_MEMORY_LIMIT;
    }

    return hb_resample_f32_to_s16le_16k_mono(
        src_interleaved_f32,
        src_frames,
        src_rate,
        src_channels,
        out_s16le,
        out_capacity_samples,
        out_written_samples
    );
}

hb_stream_buffer_profile_t hb_default_network_stream_profile(
    hb_network_profile_kind_t kind
) {
    hb_stream_buffer_profile_t profile;
    switch (kind) {
        case HB_NET_LAN_SMB:
            profile.probesize_bytes = 1024U * 1024U;
            profile.analyzeduration_us = 1500000;
            profile.rw_timeout_us = 5000000;
            profile.reconnect_enable = 1U;
            profile.reconnect_streamed = 1U;
            profile.reconnect_delay_max_s = 3U;
            profile.range_prefetch_bytes = 1024U * 1024U;
            profile.seek_prefetch_window_bytes = 2U * 1024U * 1024U;
            profile.max_ring_buffer_bytes = 16U * 1024U * 1024U;
            break;
        case HB_NET_WAN_WEBDAV:
            profile.probesize_bytes = 2U * 1024U * 1024U;
            profile.analyzeduration_us = 3000000;
            profile.rw_timeout_us = 10000000;
            profile.reconnect_enable = 1U;
            profile.reconnect_streamed = 1U;
            profile.reconnect_delay_max_s = 5U;
            profile.range_prefetch_bytes = 2U * 1024U * 1024U;
            profile.seek_prefetch_window_bytes = 4U * 1024U * 1024U;
            profile.max_ring_buffer_bytes = 32U * 1024U * 1024U;
            break;
        case HB_NET_LOCAL:
        default:
            profile.probesize_bytes = 512U * 1024U;
            profile.analyzeduration_us = 500000;
            profile.rw_timeout_us = 2000000;
            profile.reconnect_enable = 0U;
            profile.reconnect_streamed = 0U;
            profile.reconnect_delay_max_s = 0U;
            profile.range_prefetch_bytes = 256U * 1024U;
            profile.seek_prefetch_window_bytes = 512U * 1024U;
            profile.max_ring_buffer_bytes = 4U * 1024U * 1024U;
            break;
    }
    return profile;
}

hb_status_t hb_format_ffmpeg_demuxer_opts(
    const hb_stream_buffer_profile_t *profile,
    char *out_buf,
    size_t out_buf_size
) {
    if (profile == NULL || out_buf == NULL || out_buf_size == 0U) {
        return HB_ERR_INVALID_ARG;
    }
    if (profile->analyzeduration_us < 0 || profile->rw_timeout_us < 0) {
        return HB_ERR_INVALID_ARG;
    }

    int written = snprintf(
        out_buf,
        out_buf_size,
        "probesize=%" PRIu64
        ";analyzeduration=%" PRId64
        ";rw_timeout=%" PRId64
        ";reconnect=%u"
        ";reconnect_streamed=%u"
        ";reconnect_delay_max=%" PRIu32
        ";range_prefetch_bytes=%" PRIu64
        ";seek_prefetch_window_bytes=%" PRIu64
        ";max_ring_buffer_bytes=%" PRIu64,
        profile->probesize_bytes,
        profile->analyzeduration_us,
        profile->rw_timeout_us,
        (unsigned int)(profile->reconnect_enable ? 1U : 0U),
        (unsigned int)(profile->reconnect_streamed ? 1U : 0U),
        profile->reconnect_delay_max_s,
        profile->range_prefetch_bytes,
        profile->seek_prefetch_window_bytes,
        profile->max_ring_buffer_bytes
    );

    if (written < 0) {
        out_buf[0] = '\0';
        return HB_ERR_IO;
    }
    if ((size_t)written >= out_buf_size) {
        out_buf[0] = '\0';
        return HB_ERR_BUFFER_TOO_SMALL;
    }
    return HB_OK;
}

#ifdef HANBAM_WITH_FFMPEG
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/avutil.h>
#include <libavutil/channel_layout.h>
#include <libavutil/dict.h>
#include <libavutil/opt.h>
#include <libswresample/swresample.h>
#include <libswscale/swscale.h>
#endif

hb_status_t hb_ffmpeg_runtime_info(char *out_buf, size_t out_buf_size) {
    if (out_buf == NULL || out_buf_size == 0U) {
        return HB_ERR_INVALID_ARG;
    }

#ifdef HANBAM_WITH_FFMPEG
    const char *cfg = avutil_configuration();
    if (cfg != NULL) {
        if (strstr(cfg, "--enable-gpl") != NULL || strstr(cfg, "--enable-nonfree") != NULL) {
            out_buf[0] = '\0';
            return HB_ERR_UNSUPPORTED_CODEC;
        }
    }

    unsigned u = avutil_version();
    unsigned sr = swresample_version();
    unsigned ss = swscale_version();
    unsigned c = avcodec_version();
    unsigned f = avformat_version();

    int written = snprintf(
        out_buf,
        out_buf_size,
        "lgpl=v2.1;dynamic=1;libavutil=%u.%u.%u;libswresample=%u.%u.%u;libswscale=%u.%u.%u;libavcodec=%u.%u.%u;libavformat=%u.%u.%u",
        AV_VERSION_MAJOR(u), AV_VERSION_MINOR(u), AV_VERSION_MICRO(u),
        AV_VERSION_MAJOR(sr), AV_VERSION_MINOR(sr), AV_VERSION_MICRO(sr),
        AV_VERSION_MAJOR(ss), AV_VERSION_MINOR(ss), AV_VERSION_MICRO(ss),
        AV_VERSION_MAJOR(c), AV_VERSION_MINOR(c), AV_VERSION_MICRO(c),
        AV_VERSION_MAJOR(f), AV_VERSION_MINOR(f), AV_VERSION_MICRO(f)
    );
#else
    int written = snprintf(
        out_buf,
        out_buf_size,
        "lgpl=v2.1;dynamic=1;mode=standalone;libs=libavutil,libswresample,libswscale,libavcodec,libavformat"
    );
#endif

    if (written < 0) {
        out_buf[0] = '\0';
        return HB_ERR_IO;
    }
    if ((size_t)written >= out_buf_size) {
        out_buf[0] = '\0';
        return HB_ERR_BUFFER_TOO_SMALL;
    }
    return HB_OK;
}

static int has_prefix_ci(const char *s, const char *prefix) {
    if (s == NULL || prefix == NULL) {
        return 0;
    }
    while (*prefix != '\0') {
        if (*s == '\0' || tolower((unsigned char)*s) != tolower((unsigned char)*prefix)) {
            return 0;
        }
        s++;
        prefix++;
    }
    return 1;
}

static int contains_ci(const char *haystack, const char *needle) {
    if (haystack == NULL || needle == NULL || *needle == '\0') {
        return 0;
    }
    for (const char *h = haystack; *h != '\0'; h++) {
        const char *a = h;
        const char *b = needle;
        while (*a != '\0' && *b != '\0' && tolower((unsigned char)*a) == tolower((unsigned char)*b)) {
            a++;
            b++;
        }
        if (*b == '\0') {
            return 1;
        }
    }
    return 0;
}

/* Enforces safe media URI schemes, prevents CRLF injection, and blocks inline credentials/tokens. */
static int is_safe_media_uri(const char *uri) {
    if (uri == NULL || uri[0] == '\0') {
        return 0;
    }
    for (const unsigned char *p = (const unsigned char *)uri; *p != '\0'; p++) {
        if (*p < 0x20U || *p == 0x7FU) {
            return 0;
        }
    }
    int is_http = has_prefix_ci(uri, "http://") || has_prefix_ci(uri, "https://");
    int is_file = has_prefix_ci(uri, "file://");
    int is_abs_path = (uri[0] == '/');
    if (!is_http && !is_file && !is_abs_path) {
        return 0;
    }
    const char *scheme_sep = strstr(uri, "://");
    if (scheme_sep != NULL) {
        const char *authority = scheme_sep + 3;
        for (const char *p = authority; *p != '\0' && *p != '/' && *p != '?' && *p != '#'; p++) {
            if (*p == '@') {
                return 0;
            }
        }
    }
    const char *query = strchr(uri, '?');
    if (query != NULL) {
        if (contains_ci(query, "password=") ||
            contains_ci(query, "access_token=") ||
            contains_ci(query, "refresh_token=") ||
            contains_ci(query, "client_secret=") ||
            contains_ci(query, "token=")) {
            return 0;
        }
    }
    return 1;
}

hb_status_t hb_probe_media_uri(
    const char *media_uri,
    hb_network_profile_kind_t net_kind,
    hb_stream_probe_t *out_probe
) {
    if (media_uri == NULL || media_uri[0] == '\0' || out_probe == NULL) {
        return HB_ERR_INVALID_ARG;
    }
    memset(out_probe, 0, sizeof(*out_probe));
    if (!is_safe_media_uri(media_uri)) {
        return HB_ERR_INVALID_ARG;
    }

#ifdef HANBAM_WITH_FFMPEG
    hb_stream_buffer_profile_t profile = hb_default_network_stream_profile(net_kind);
    AVDictionary *opts = NULL;
    char num_buf[32];

    snprintf(num_buf, sizeof(num_buf), "%" PRIu64, profile.probesize_bytes);
    av_dict_set(&opts, "probesize", num_buf, 0);
    snprintf(num_buf, sizeof(num_buf), "%" PRId64, profile.analyzeduration_us);
    av_dict_set(&opts, "analyzeduration", num_buf, 0);
    snprintf(num_buf, sizeof(num_buf), "%" PRId64, profile.rw_timeout_us);
    av_dict_set(&opts, "rw_timeout", num_buf, 0);
    if (profile.reconnect_enable) {
        av_dict_set(&opts, "reconnect", "1", 0);
        av_dict_set(&opts, "reconnect_streamed", profile.reconnect_streamed ? "1" : "0", 0);
        snprintf(num_buf, sizeof(num_buf), "%" PRIu32, profile.reconnect_delay_max_s);
        av_dict_set(&opts, "reconnect_delay_max", num_buf, 0);
    }

    AVFormatContext *fmt_ctx = NULL;
    int open_rc = avformat_open_input(&fmt_ctx, media_uri, NULL, &opts);
    av_dict_free(&opts);
    if (open_rc < 0 || fmt_ctx == NULL) {
        return HB_ERR_IO;
    }

    if (avformat_find_stream_info(fmt_ctx, NULL) < 0) {
        avformat_close_input(&fmt_ctx);
        return HB_ERR_IO;
    }

    if (fmt_ctx->duration != AV_NOPTS_VALUE && fmt_ctx->duration > 0) {
        out_probe->duration_ms = fmt_ctx->duration / 1000;
    }

    int v_idx = av_find_best_stream(fmt_ctx, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);
    if (v_idx >= 0) {
        const AVCodecParameters *vpar = fmt_ctx->streams[v_idx]->codecpar;
        out_probe->video_width = vpar->width;
        out_probe->video_height = vpar->height;
        const char *vname = avcodec_get_name(vpar->codec_id);
        if (vname != NULL) {
            snprintf(out_probe->video_codec, sizeof(out_probe->video_codec), "%s", vname);
        }
        /* Patented decoders are disabled in LGPL build, so NULL -> delegate to OS HW decoder. */
        out_probe->requires_hw_video_decoder = (avcodec_find_decoder(vpar->codec_id) == NULL) ? 1U : 0U;
    }

    int a_idx = av_find_best_stream(fmt_ctx, AVMEDIA_TYPE_AUDIO, -1, -1, NULL, 0);
    if (a_idx >= 0) {
        const AVCodecParameters *apar = fmt_ctx->streams[a_idx]->codecpar;
        out_probe->audio_sample_rate = apar->sample_rate;
        out_probe->audio_channels = apar->ch_layout.nb_channels;
        const char *aname = avcodec_get_name(apar->codec_id);
        if (aname != NULL) {
            snprintf(out_probe->audio_codec, sizeof(out_probe->audio_codec), "%s", aname);
        }
        out_probe->requires_hw_audio_decoder = (avcodec_find_decoder(apar->codec_id) == NULL) ? 1U : 0U;
    }

    avformat_close_input(&fmt_ctx);
    return HB_OK;
#else
    (void)net_kind;
    return HB_ERR_UNSUPPORTED_CODEC;
#endif
}
