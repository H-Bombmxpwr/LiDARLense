import Foundation

enum Units {
    static let feetPerMeter: Float = 3.28084

    /// Compact on-screen distance, e.g. "1.2 m" or "4.5 ft".
    static func display(_ meters: Float, _ unit: DistanceUnit) -> String {
        switch unit {
        case .meters:
            return String(format: "%.1f m", meters)
        case .feet:
            let feet = meters * feetPerMeter
            return feet < 10 ? String(format: "%.1f ft", feet) : String(format: "%.0f ft", feet)
        }
    }

    /// Distance phrased for speech, e.g. "1.5 meters", "80 centimeters", "4 feet".
    static func spoken(_ meters: Float, _ unit: DistanceUnit) -> String {
        switch unit {
        case .meters:
            if meters < 1 {
                let cm = max(10, Int((meters * 10).rounded()) * 10)
                return "\(cm) centimeters"
            }
            let rounded = (meters * 2).rounded() / 2 // nearest half meter
            if rounded == rounded.rounded() {
                let whole = Int(rounded)
                return whole == 1 ? "1 meter" : "\(whole) meters"
            }
            return String(format: "%.1f meters", rounded)
        case .feet:
            let feet = max(1, Int((meters * feetPerMeter).rounded()))
            return feet == 1 ? "1 foot" : "\(feet) feet"
        }
    }

    /// Short label for a range preset, e.g. "1.5 m" or "10 ft".
    static func rangeLabel(_ meters: Float, _ unit: DistanceUnit) -> String {
        switch unit {
        case .meters:
            return meters == meters.rounded() ? "\(Int(meters)) m" : String(format: "%.1f m", meters)
        case .feet:
            return "\(Int((meters * feetPerMeter).rounded())) ft"
        }
    }
}

enum Direction {
    /// Azimuth in radians, negative = left of where the phone points.
    static func word(_ azimuth: Float) -> String {
        switch azimuth {
        case ..<(-0.30): return "left"
        case ..<(-0.10): return "slightly left"
        case ...0.10: return "ahead"
        case ...0.30: return "slightly right"
        default: return "right"
        }
    }

    /// All the way around you, for things that may be out of view: "ahead", "to your left", "behind you"…
    static func around(_ azimuth: Float) -> String {
        switch abs(azimuth) {
        case ..<0.45: return "ahead"
        case ..<2.2: return azimuth < 0 ? "to your left" : "to your right"
        default: return "behind you"
        }
    }

    static func shortWord(_ azimuth: Float) -> String {
        switch azimuth {
        case ..<(-0.10): return "left"
        case ...0.10: return "ahead"
        default: return "right"
        }
    }
}

enum Labels {
    /// Friendlier names for COCO class labels.
    static func friendly(_ raw: String) -> String {
        switch raw {
        case "dining table": return "table"
        case "potted plant": return "plant"
        case "cell phone": return "phone"
        case "tv", "tvmonitor": return "TV"
        case "sofa": return "couch"
        case "diningtable": return "table"
        case "pottedplant": return "plant"
        case "motorbike": return "motorcycle"
        default: return raw
        }
    }
}
