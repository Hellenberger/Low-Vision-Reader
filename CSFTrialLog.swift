//
//  CSFTrialLog.swift
//  Low Vision Reader
//
//  Codable trial logging + JSON export.
//

import Foundation

enum TestedEye: String, Codable, CaseIterable {
    case left
    case right
}

struct CSFTrialRecord: Codable {
    var timestampISO8601: String
    var eye: TestedEye
    var frequencyCPD: Double
    var stimulusLogCS: Double
    var contrast: Double
    var orientation: GaborOrientation
    var response: GaborOrientation
    var correct: Bool
    var ppd: Double
    var meanLuminance: Double
    var sigmaDeg: Double
    var phaseRadians: Double
    var stimulusDurationMs: Int
    var effectiveGamma: Double
    var screenBrightness: Double
}

struct CSFFrequencyResult: Codable {
    var frequencyCPD: Double
    var thresholdLogCS_median: Double
    var ciLow: Double
    var ciHigh: Double
    var contrastThreshold: Double
    var contrastSensitivity: Double
}

struct CSFTestResultBundle: Codable {
    var createdISO8601: String
    var headsetProfile: HeadsetProfile
    var eye: TestedEye
    var results: [CSFFrequencyResult]
    var trials: [CSFTrialRecord]
}

final class CSFJSONExporter {
    static func export(bundle: CSFTestResultBundle, fileNamePrefix: String = "CSF_Test") throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(bundle)

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyyMMdd_HHmmss"
        let stamp = df.string(from: Date())

        let name = "\(fileNamePrefix)_\(bundle.eye.rawValue)_\(stamp).json"
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(name)

        try data.write(to: url, options: [.atomic])
        return url
    }

    static func iso8601Now() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: Date())
    }
}
