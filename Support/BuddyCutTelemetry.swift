import Foundation
import os

enum BuddyCutTelemetry {
    static let subsystem = "com.buddycut.app"
    static let importLog = SignpostLog(category: "import")
    static let audioExtraction = SignpostLog(category: "audio_extraction")
    static let audioEnvelope = SignpostLog(category: "audio_envelope")
    static let transcription = SignpostLog(category: "transcription")
    static let composition = SignpostLog(category: "composition")
    static let export = SignpostLog(category: "export")
}

struct SignpostLog {
    let logger: Logger
    let signposter: OSSignposter

    init(category: String) {
        let logger = Logger(subsystem: BuddyCutTelemetry.subsystem, category: category)
        self.logger = logger
        self.signposter = OSSignposter(logger: logger)
    }

    func beginInterval(_ name: StaticString) -> OSSignpostIntervalState {
        signposter.beginInterval(name)
    }

    func endInterval(_ name: StaticString, _ state: OSSignpostIntervalState) {
        signposter.endInterval(name, state)
    }
}
