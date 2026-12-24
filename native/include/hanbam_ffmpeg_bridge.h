#ifndef HANBAM_FFMPEG_BRIDGE_H
#define HANBAM_FFMPEG_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Canonical status codes returned by Hanbam FFmpeg bridge C ABI functions.
 */
typedef enum hb_status_t {
    HB_OK = 0,
    HB_EOF = 1,
    HB_ERR_INVALID_ARG = -1,
    HB_ERR_UNSUPPORTED_CODEC = -2,
    HB_ERR_BUFFER_TOO_SMALL = -3,
    HB_ERR_IO = -4,
    HB_ERR_MEMORY_LIMIT = -5,
} hb_status_t;

#define HB_PCM_TARGET_SAMPLE_RATE 16000
#define HB_PCM_TARGET_CHANNELS 1
#define HB_PCM_S16LE_BYTES_PER_SAMPLE 2U
#define HB_PCM_DEFAULT_MEMORY_BUDGET_BYTES (4U * 1024U * 1024U)

/**
 * Configuration for chunked 16 kHz mono 16-bit signed little-endian (S16LE)
 * PCM audio extraction designed to keep mobile peak memory bounded.
 * Backed by dynamically linked libavformat, libavcodec, and libswresample.
 */
typedef struct hb_pcm_extract_config_t {
    int32_t target_sample_rate;      /* Default: 16000 Hz */
    int32_t target_channels;         /* Default: 1 (mono) */
    uint32_t bytes_per_sample;       /* Fixed: 2 bytes (S16LE) */
    uint32_t chunk_duration_ms;      /* Chunk window length in milliseconds */
    size_t max_memory_budget_bytes;  /* Hard upper bound per extracted chunk */
} hb_pcm_extract_config_t;

/**
 * Network transport presets for demuxer probe and Range Request prefetch tuning.
 */
typedef enum hb_network_profile_kind_t {
    HB_NET_LOCAL = 0,
    HB_NET_LAN_SMB = 1,
    HB_NET_WAN_WEBDAV = 2,
} hb_network_profile_kind_t;

/**
 * Seek-latency and reconnect tuning parameters for AVDictionary / demuxer setup.
 */
typedef struct hb_stream_buffer_profile_t {
    uint64_t probesize_bytes;
    int64_t analyzeduration_us;
    int64_t rw_timeout_us;
    uint8_t reconnect_enable;
    uint8_t reconnect_streamed;
    uint32_t reconnect_delay_max_s;
    uint64_t range_prefetch_bytes;
    uint64_t seek_prefetch_window_bytes;
    uint64_t max_ring_buffer_bytes;
} hb_stream_buffer_profile_t;

/**
 * Lightweight metadata snapshot produced by the demuxer probe stage.
 * Patented codecs must be routed to OS hardware decoders only.
 */
typedef struct hb_stream_probe_t {
    int64_t duration_ms;
    int32_t video_width;
    int32_t video_height;
    int32_t audio_sample_rate;
    int32_t audio_channels;
    uint8_t requires_hw_video_decoder;
    uint8_t requires_hw_audio_decoder;
    char video_codec[32];
    char audio_codec[32];
} hb_stream_probe_t;

/**
 * Maps a raw codec identifier to a technical, trademark-free display badge.
 * Never returns commercial brand names.
 */
const char *hb_format_audio_badge(const char *codec_name);

/**
 * Returns the canonical list of dynamically linked FFmpeg library names.
 * Sets *count to the number of entries when count is non-NULL.
 */
const char *const *hb_required_dynamic_libs(size_t *count);

/**
 * Builds a default 16 kHz mono S16LE PCM extraction config for the requested
 * chunk duration in milliseconds.
 */
hb_pcm_extract_config_t hb_pcm_config_default_16k_mono(uint32_t chunk_duration_ms);

/**
 * Validates a PCM extraction config, enforcing 16 kHz mono S16LE parameters,
 * non-zero chunk duration, and chunk byte footprint <= max_memory_budget_bytes.
 *
 * Returns HB_OK, HB_ERR_INVALID_ARG, or HB_ERR_MEMORY_LIMIT.
 */
hb_status_t hb_pcm_validate_config(const hb_pcm_extract_config_t *cfg);

/**
 * Downmixes interleaved float32 PCM frames to mono, resamples via linear
 * interpolation to 16 kHz, and clamps samples to signed 16-bit S16LE.
 *
 * Returns:
 *   HB_OK                   on success (*out_written_samples updated)
 *   HB_ERR_INVALID_ARG      on invalid pointers, sample rate, or channel count
 *   HB_ERR_BUFFER_TOO_SMALL if out_capacity_samples cannot hold output frames
 *   HB_ERR_MEMORY_LIMIT     on integer overflow calculating output/input size
 */
hb_status_t hb_resample_f32_to_s16le_16k_mono(
    const float *in_samples,
    size_t in_frames,
    int32_t in_sample_rate,
    int32_t in_channels,
    int16_t *out_s16,
    size_t out_capacity_samples,
    size_t *out_written_samples
);

/**
 * Validates extraction configuration and memory budget before resampling a
 * source float32 interleaved audio chunk into 16 kHz mono S16LE output.
 *
 * Returns:
 *   HB_OK                   when the chunk is converted successfully
 *   HB_EOF                  when src_frames == 0 (end of stream)
 *   HB_ERR_INVALID_ARG      on invalid config, pointers, rate, or channel count
 *   HB_ERR_BUFFER_TOO_SMALL if out_capacity_samples is insufficient
 *   HB_ERR_MEMORY_LIMIT     if chunk or output exceeds max_memory_budget_bytes
 */
hb_status_t hb_extract_pcm16k_mono_chunk(
    const hb_pcm_extract_config_t *cfg,
    const float *src_interleaved_f32,
    size_t src_frames,
    int32_t src_rate,
    int32_t src_channels,
    int16_t *out_s16le,
    size_t out_capacity_samples,
    size_t *out_written_samples
);

/**
 * Returns the default streaming buffer / Range Request prefetch preset for the
 * given network profile kind. Unknown kinds fall back to HB_NET_LOCAL.
 */
hb_stream_buffer_profile_t hb_default_network_stream_profile(
    hb_network_profile_kind_t kind
);

/**
 * Formats a stream buffer profile into AVDictionary-ready semicolon-separated
 * key=value options.
 *
 * Returns:
 *   HB_OK                   on success
 *   HB_ERR_INVALID_ARG      on NULL pointers, zero buffer size, or negative values
 *   HB_ERR_BUFFER_TOO_SMALL if out_buf_size cannot hold the formatted string
 *   HB_ERR_IO               if string formatting fails
 */
hb_status_t hb_format_ffmpeg_demuxer_opts(
    const hb_stream_buffer_profile_t *profile,
    char *out_buf,
    size_t out_buf_size
);

/**
 * Queries the dynamically linked FFmpeg runtime library versions and verifies
 * LGPL v2.1 compliance (no GPL/nonfree flags in avutil_configuration).
 *
 * Returns HB_OK on success, HB_ERR_UNSUPPORTED_CODEC if GPL/nonfree is detected,
 * HB_ERR_INVALID_ARG on bad args, or HB_ERR_BUFFER_TOO_SMALL if out_buf is small.
 */
hb_status_t hb_ffmpeg_runtime_info(char *out_buf, size_t out_buf_size);

/**
 * Probes a media URI using dynamically linked libavformat/libavcodec.
 * Patented codecs (disabled in LGPL SW build) set requires_hw_*_decoder = 1.
 * When compiled without HANBAM_WITH_FFMPEG, returns HB_ERR_UNSUPPORTED_CODEC.
 */
hb_status_t hb_probe_media_uri(
    const char *media_uri,
    hb_network_profile_kind_t net_kind,
    hb_stream_probe_t *out_probe
);

/**
 * Probes a media URI and serializes hb_stream_probe_t plus its technical audio
 * badge into a compact JSON object suitable for cross-platform Swift/Kotlin bridges.
 */
hb_status_t hb_probe_media_uri_json(
    const char *media_uri,
    hb_network_profile_kind_t net_kind,
    char *out_json_buf,
    size_t out_json_buf_size
);

/**
 * Demuxes, decodes (royalty-free LGPL codecs only), and resamples an audio window
 * [start_ms, start_ms + duration_ms) from media_uri into 16 kHz mono S16LE PCM
 * using dynamically linked libavformat, libavcodec, and libswresample.
 *
 * Returns:
 *   HB_OK                    on success (*out_written_samples set)
 *   HB_EOF                   when start_ms is at or past end of stream
 *   HB_ERR_UNSUPPORTED_CODEC when audio codec requires OS hardware decoding
 *   HB_ERR_INVALID_ARG / HB_ERR_BUFFER_TOO_SMALL / HB_ERR_MEMORY_LIMIT / HB_ERR_IO
 */
hb_status_t hb_decode_media_pcm16k_window(
    const char *media_uri,
    int64_t start_ms,
    uint32_t duration_ms,
    int16_t *out_s16le,
    size_t out_capacity_samples,
    size_t *out_written_samples
);

#ifdef __cplusplus
}
#endif

#endif /* HANBAM_FFMPEG_BRIDGE_H */
