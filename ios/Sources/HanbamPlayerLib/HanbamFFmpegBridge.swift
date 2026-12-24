import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public enum NetworkStreamProfileKind: Int32, CaseIterable, Sendable {
    case local = 0
    case lanSMB = 1
    case wanWebDAV = 2
}

public struct NetworkStreamProfilePreset: Equatable, Sendable {
    public let kind: NetworkStreamProfileKind
    public let probesizeBytes: Int64
    public let analyzedurationUs: Int64
    public let rwTimeoutUs: Int64
    public let reconnectEnabled: Bool
    public let rangePrefetchBytes: Int64
    public let seekPrefetchWindowBytes: Int64
    public let maxRingBufferBytes: Int64
    public let rawOptions: String

    public init(
        kind: NetworkStreamProfileKind,
        probesizeBytes: Int64,
        analyzedurationUs: Int64,
        rwTimeoutUs: Int64,
        reconnectEnabled: Bool,
        rangePrefetchBytes: Int64,
        seekPrefetchWindowBytes: Int64,
        maxRingBufferBytes: Int64,
        rawOptions: String
    ) {
        self.kind = kind
        self.probesizeBytes = probesizeBytes
        self.analyzedurationUs = analyzedurationUs
        self.rwTimeoutUs = rwTimeoutUs
        self.reconnectEnabled = reconnectEnabled
        self.rangePrefetchBytes = rangePrefetchBytes
        self.seekPrefetchWindowBytes = seekPrefetchWindowBytes
        self.maxRingBufferBytes = maxRingBufferBytes
        self.rawOptions = rawOptions
    }
}

public struct MediaStreamProbe: Equatable, Sendable {
    public let durationMs: Int64
    public let videoWidth: Int32
    public let videoHeight: Int32
    public let audioSampleRate: Int32
    public let audioChannels: Int32
    public let requiresHwVideoDecoder: Bool
    public let requiresHwAudioDecoder: Bool
    public let videoCodec: String
    public let audioCodec: String
    public let audioBadge: String

    public init(
        durationMs: Int64,
        videoWidth: Int32,
        videoHeight: Int32,
        audioSampleRate: Int32,
        audioChannels: Int32,
        requiresHwVideoDecoder: Bool,
        requiresHwAudioDecoder: Bool,
        videoCodec: String,
        audioCodec: String,
        audioBadge: String
    ) {
        self.durationMs = durationMs
        self.videoWidth = videoWidth
        self.videoHeight = videoHeight
        self.audioSampleRate = audioSampleRate
        self.audioChannels = audioChannels
        self.requiresHwVideoDecoder = requiresHwVideoDecoder
        self.requiresHwAudioDecoder = requiresHwAudioDecoder
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
        self.audioBadge = audioBadge
    }

    private struct RawJSON: Decodable {
        let duration_ms: Int64
        let video_width: Int32
        let video_height: Int32
        let audio_sample_rate: Int32
        let audio_channels: Int32
        let requires_hw_video_decoder: Int
        let requires_hw_audio_decoder: Int
        let video_codec: String
        let audio_codec: String
        let audio_badge: String
    }

    public static func fromJSON(_ json: String) -> MediaStreamProbe? {
        guard let data = json.data(using: .utf8),
              let raw = try? JSONDecoder().decode(RawJSON.self, from: data) else {
            return nil
        }
        return MediaStreamProbe(
            durationMs: raw.duration_ms,
            videoWidth: raw.video_width,
            videoHeight: raw.video_height,
            audioSampleRate: raw.audio_sample_rate,
            audioChannels: raw.audio_channels,
            requiresHwVideoDecoder: raw.requires_hw_video_decoder != 0,
            requiresHwAudioDecoder: raw.requires_hw_audio_decoder != 0,
            videoCodec: raw.video_codec,
            audioCodec: raw.audio_codec,
            audioBadge: raw.audio_badge
        )
    }
}

public enum PCMWindowDecodeOutcome: Equatable, Sendable {
    case samples([Int16])
    case requiresHardwareDecoder
    case eof
    case failure(Int32)
}

/// Dynamic C ABI wrapper around `HanbamBridge` + canonical LGPL v2.1 FFmpeg dynamic frameworks
/// (`libavutil`, `libswresample`, `libswscale`, `libavcodec`, `libavformat`).
public final class HanbamFFmpegBridge {
    public static let shared = HanbamFFmpegBridge()

    private struct CStreamBufferProfile {
        var probesize_bytes: UInt64
        var analyzeduration_us: Int64
        var rw_timeout_us: Int64
        var reconnect_enable: UInt8
        var reconnect_streamed: UInt8
        var _pad0: UInt16 = 0
        var reconnect_delay_max_s: UInt32
        var range_prefetch_bytes: UInt64
        var seek_prefetch_window_bytes: UInt64
        var max_ring_buffer_bytes: UInt64

        static func defaultProfile(for kind: NetworkStreamProfileKind) -> CStreamBufferProfile {
            switch kind {
            case .lanSMB:
                return CStreamBufferProfile(
                    probesize_bytes: 1_024 * 1_024,
                    analyzeduration_us: 1_500_000,
                    rw_timeout_us: 5_000_000,
                    reconnect_enable: 1,
                    reconnect_streamed: 1,
                    reconnect_delay_max_s: 3,
                    range_prefetch_bytes: 1_024 * 1_024,
                    seek_prefetch_window_bytes: 2 * 1_024 * 1_024,
                    max_ring_buffer_bytes: 16 * 1_024 * 1_024
                )
            case .wanWebDAV:
                return CStreamBufferProfile(
                    probesize_bytes: 2 * 1_024 * 1_024,
                    analyzeduration_us: 3_000_000,
                    rw_timeout_us: 10_000_000,
                    reconnect_enable: 1,
                    reconnect_streamed: 1,
                    reconnect_delay_max_s: 5,
                    range_prefetch_bytes: 2 * 1_024 * 1_024,
                    seek_prefetch_window_bytes: 4 * 1_024 * 1_024,
                    max_ring_buffer_bytes: 32 * 1_024 * 1_024
                )
            case .local:
                return CStreamBufferProfile(
                    probesize_bytes: 512 * 1_024,
                    analyzeduration_us: 500_000,
                    rw_timeout_us: 2_000_000,
                    reconnect_enable: 0,
                    reconnect_streamed: 0,
                    reconnect_delay_max_s: 0,
                    range_prefetch_bytes: 256 * 1_024,
                    seek_prefetch_window_bytes: 512 * 1_024,
                    max_ring_buffer_bytes: 4 * 1_024 * 1_024
                )
            }
        }
    }

    private typealias BadgeFn = @convention(c) (UnsafePointer<CChar>?) -> UnsafePointer<CChar>?
    private typealias RuntimeInfoFn = @convention(c) (UnsafeMutablePointer<CChar>?, Int) -> Int32
    private typealias FormatDemuxerOptsFn = @convention(c) (UnsafeRawPointer?, UnsafeMutablePointer<CChar>?, Int) -> Int32
    private typealias ProbeJSONFn = @convention(c) (UnsafePointer<CChar>?, Int32, UnsafeMutablePointer<CChar>?, Int) -> Int32
    private typealias DecodeWindowFn = @convention(c) (UnsafePointer<CChar>?, Int64, UInt32, UnsafeMutablePointer<Int16>?, Int, UnsafeMutablePointer<Int>?) -> Int32
    private typealias ResampleF32Fn = @convention(c) (
        UnsafePointer<Float>?,
        Int,
        Int32,
        Int32,
        UnsafeMutablePointer<Int16>?,
        Int,
        UnsafeMutablePointer<Int>?
    ) -> Int32

    private let handle: UnsafeMutableRawPointer?
    private let fnBadge: BadgeFn?
    private let fnRuntimeInfo: RuntimeInfoFn?
    private let fnFormatDemuxerOpts: FormatDemuxerOptsFn?
    private let fnProbeJSON: ProbeJSONFn?
    private let fnDecodeWindow: DecodeWindowFn?
    private let fnResampleF32: ResampleF32Fn?

    public let loadedLibraryPath: String?

    public var isLoaded: Bool {
        handle != nil && fnRuntimeInfo != nil
    }

    public init(searchPaths: [String]? = nil) {
        let candidates = searchPaths ?? Self.defaultLibrarySearchPaths()
        var opened: UnsafeMutableRawPointer?
        var resolvedPath: String?

        if let selfHandle = dlopen(nil, RTLD_NOW | RTLD_GLOBAL),
           dlsym(selfHandle, "hb_ffmpeg_runtime_info") != nil {
            opened = selfHandle
            resolvedPath = "<embedded>"
        }

        if opened == nil {
            for candidate in candidates {
                if let h = dlopen(candidate, RTLD_NOW | RTLD_LOCAL) {
                    if dlsym(h, "hb_ffmpeg_runtime_info") != nil {
                        opened = h
                        resolvedPath = candidate
                        break
                    }
                    dlclose(h)
                }
            }
        }

        self.handle = opened
        self.loadedLibraryPath = resolvedPath
        self.fnBadge = opened.flatMap { Self.bind($0, "hb_format_audio_badge") }
        self.fnRuntimeInfo = opened.flatMap { Self.bind($0, "hb_ffmpeg_runtime_info") }
        self.fnFormatDemuxerOpts = opened.flatMap { Self.bind($0, "hb_format_ffmpeg_demuxer_opts") }
        self.fnProbeJSON = opened.flatMap { Self.bind($0, "hb_probe_media_uri_json") }
        self.fnDecodeWindow = opened.flatMap { Self.bind($0, "hb_decode_media_pcm16k_window") }
        self.fnResampleF32 = opened.flatMap { Self.bind($0, "hb_resample_f32_to_s16le_16k_mono") }
    }

    private static func bind<T>(_ handle: UnsafeMutableRawPointer, _ name: String) -> T? {
        guard let sym = dlsym(handle, name) else { return nil }
        return unsafeBitCast(sym, to: T.self)
    }

    private static func defaultLibrarySearchPaths() -> [String] {
        var paths: [String] = []
        if let fwDir = Bundle.main.privateFrameworksPath {
            paths.append("\(fwDir)/HanbamBridge.framework/HanbamBridge")
        }
        paths.append("@rpath/HanbamBridge.framework/HanbamBridge")

        #if DEBUG && os(macOS)
        if let envPath = ProcessInfo.processInfo.environment["HANBAM_BRIDGE_LIB_PATH"], !envPath.isEmpty {
            paths.append(envPath)
        }
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("native/out/macos-arm64/libhanbam_bridge.dylib").path
            if FileManager.default.fileExists(atPath: candidate) {
                paths.append(candidate)
                break
            }
            dir.deleteLastPathComponent()
        }
        #endif
        return paths
    }

    public func formatAudioBadge(_ codecName: String) -> String? {
        guard let fn = fnBadge else { return nil }
        return codecName.withCString { cStr in
            guard let ptr = fn(cStr) else { return nil }
            return String(cString: ptr)
        }
    }

    public func runtimeLibrarySummary() -> String? {
        guard let fn = fnRuntimeInfo else { return nil }
        var buffer = [CChar](repeating: 0, count: 512)
        let status = buffer.withUnsafeMutableBufferPointer { ptr in
            fn(ptr.baseAddress, ptr.count)
        }
        guard status == 0 else { return nil }
        return String(cString: buffer)
    }

    public func defaultDemuxerOptions(for kind: NetworkStreamProfileKind) -> String? {
        guard let fmt = fnFormatDemuxerOpts else { return nil }
        var profile = CStreamBufferProfile.defaultProfile(for: kind)
        var buffer = [CChar](repeating: 0, count: 512)
        let status = buffer.withUnsafeMutableBufferPointer { ptr in
            withUnsafeBytes(of: &profile) { profileBytes in
                fmt(profileBytes.baseAddress, ptr.baseAddress, ptr.count)
            }
        }
        guard status == 0 else { return nil }
        return String(cString: buffer)
    }

    public func streamProfilePreset(for kind: NetworkStreamProfileKind) -> NetworkStreamProfilePreset? {
        guard let raw = defaultDemuxerOptions(for: kind) else { return nil }
        var kv: [String: Int64] = [:]
        for pair in raw.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            if parts.count == 2, let value = Int64(parts[1]) {
                kv[String(parts[0])] = value
            }
        }
        return NetworkStreamProfilePreset(
            kind: kind,
            probesizeBytes: kv["probesize"] ?? 524_288,
            analyzedurationUs: kv["analyzeduration"] ?? 500_000,
            rwTimeoutUs: kv["rw_timeout"] ?? 2_000_000,
            reconnectEnabled: (kv["reconnect"] ?? 0) != 0,
            rangePrefetchBytes: kv["range_prefetch_bytes"] ?? 262_144,
            seekPrefetchWindowBytes: kv["seek_prefetch_window_bytes"] ?? 524_288,
            maxRingBufferBytes: kv["max_ring_buffer_bytes"] ?? (4 * 1024 * 1024),
            rawOptions: raw
        )
    }

    public func probeMedia(uri: String, profileKind: NetworkStreamProfileKind = .local) -> MediaStreamProbe? {
        guard let fn = fnProbeJSON else { return nil }
        var buffer = [CChar](repeating: 0, count: 1024)
        let status: Int32 = uri.withCString { cURI in
            buffer.withUnsafeMutableBufferPointer { ptr in
                fn(cURI, profileKind.rawValue, ptr.baseAddress, ptr.count)
            }
        }
        guard status == 0 else { return nil }
        return MediaStreamProbe.fromJSON(String(cString: buffer))
    }

    public func decodePCM16kMonoWindow(
        uri: String,
        startMs: Int64,
        durationMs: UInt32
    ) -> PCMWindowDecodeOutcome {
        guard let fn = fnDecodeWindow else {
            return .failure(-2)
        }
        let targetCap = max(1, Int(durationMs) * 16)
        var samples = [Int16](repeating: 0, count: targetCap)
        var written: Int = 0
        let status: Int32 = uri.withCString { cURI in
            samples.withUnsafeMutableBufferPointer { buf in
                fn(cURI, startMs, durationMs, buf.baseAddress, buf.count, &written)
            }
        }
        switch status {
        case 0:
            return .samples(Array(samples.prefix(written)))
        case 1:
            return .eof
        case -2:
            return .requiresHardwareDecoder
        default:
            return .failure(status)
        }
    }

    public func resampleFloat32ToPCM16kMono(
        interleavedSamples: [Float],
        sampleRate: Int32,
        channels: Int32
    ) -> [Int16]? {
        guard let resample = fnResampleF32,
              sampleRate > 0,
              channels > 0 else {
            return nil
        }
        let inFrames = interleavedSamples.count / Int(channels)
        guard inFrames > 0 else { return [] }
        let outCap = (inFrames * 16_000) / Int(sampleRate) + 16
        var outSamples = [Int16](repeating: 0, count: outCap)
        var written: Int = 0
        let status: Int32 = interleavedSamples.withUnsafeBufferPointer { inPtr in
            outSamples.withUnsafeMutableBufferPointer { outPtr in
                resample(inPtr.baseAddress, inFrames, sampleRate, channels, outPtr.baseAddress, outPtr.count, &written)
            }
        }
        guard status == 0 else { return nil }
        return Array(outSamples.prefix(written))
    }
}
