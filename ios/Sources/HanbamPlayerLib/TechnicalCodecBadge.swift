import Foundation

public enum TechnicalCodecBadge {
    /// Returns strictly technical, trademark-free codec identifiers.
    public static func format(_ codecIdentifier: String) -> String {
        switch codecIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "ac3":
            return "AC3"
        case "eac3", "ec-3":
            return "EAC3"
        case "pcm", "pcm_s16le", "pcm_s24le", "pcm_f32le":
            return "PCM"
        case "flac":
            return "FLAC"
        case "opus":
            return "OPUS"
        case "vorbis":
            return "VORBIS"
        default:
            return "HW_DECODE"
        }
    }
}
