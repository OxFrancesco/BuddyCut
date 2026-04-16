import AVFoundation
import Foundation

extension CMTime {
    var secondsValue: TimeInterval {
        guard isNumeric, seconds.isFinite else { return 0 }
        return seconds
    }
}

extension TimeInterval {
    var asCMTime: CMTime {
        CMTime(seconds: self, preferredTimescale: 600)
    }
}

extension Data {
    var utf8Data: Data { Data(self) }
}

extension String {
    var utf8Data: Data { Data(utf8) }
}
