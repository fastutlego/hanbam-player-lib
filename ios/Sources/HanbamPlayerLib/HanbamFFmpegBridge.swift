import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Dynamic C ABI wrapper around `HanbamBridge` + canonical LGPL v2.1 FFmpeg dynamic frameworks
/// (`libavutil`, `libswresample`, `libswscale`, `libavcodec`, `libavformat`).
public final class HanbamFFmpegBridge {
    public static let shared = HanbamFFmpegBridge()

    private typealias BadgeFn = @convention(c) (UnsafePointer<CChar>?) -> UnsafePointer<CChar>?
    private typealias RuntimeInfoFn = @convention(c) (UnsafeMutablePointer<CChar>?, Int) -> Int32

    private let handle: UnsafeMutableRawPointer?
    private let fnBadge: BadgeFn?
    private let fnRuntimeInfo: RuntimeInfoFn?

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
}
