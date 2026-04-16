import AVFoundation
import Foundation

actor TranscriptionService {
    enum TranscriptionError: LocalizedError {
        case missingAudioTrack
        case invalidResponse
        case httpError(Int, String)

        var errorDescription: String? {
            switch self {
            case .missingAudioTrack:
                return "The imported video does not contain an audio track for transcription."
            case .invalidResponse:
                return "ElevenLabs returned a response BuddyCut could not parse."
            case let .httpError(code, message):
                return "ElevenLabs returned HTTP \(code): \(message)"
            }
        }
    }

    func transcribe(assetURL: URL, apiKey: String) async throws -> [TranscriptWord] {
        let signpost = BuddyCutTelemetry.transcription.beginInterval("transcribe")
        defer { BuddyCutTelemetry.transcription.endInterval("transcribe", signpost) }

        let asset = AVURLAsset(url: assetURL)

        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty else {
            throw TranscriptionError.missingAudioTrack
        }

        let extractedAudio = try await exportAudio(asset: asset)
        defer { try? FileManager.default.removeItem(at: extractedAudio) }

        var request = URLRequest(url: URL(string: "https://api.elevenlabs.io/v1/speech-to-text")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")

        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = try buildMultipartBody(audioURL: extractedAudio, boundary: boundary)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TranscriptionError.invalidResponse
        }

        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw TranscriptionError.httpError(http.statusCode, message)
        }

        let decoder = JSONDecoder()
        let transcript = try decoder.decode(ElevenLabsTranscriptResponse.self, from: data)
        let words = transcript.words.map { word in
            TranscriptWord(
                id: UUID(),
                text: word.text,
                type: TranscriptWord.Kind(apiValue: word.type),
                start: word.start,
                end: word.end,
                speakerID: word.speakerID,
                isDeleted: false
            )
        }

        return words
    }

    private func exportAudio(asset: AVAsset) async throws -> URL {
        let signpost = BuddyCutTelemetry.audioExtraction.beginInterval("extract")
        defer { BuddyCutTelemetry.audioExtraction.endInterval("extract", signpost) }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("m4a")

        try? FileManager.default.removeItem(at: outputURL)

        guard let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw TranscriptionError.invalidResponse
        }

        exportSession.shouldOptimizeForNetworkUse = false
        try await exportSession.export(to: outputURL, as: .m4a)
        return outputURL
    }

    private func buildMultipartBody(audioURL: URL, boundary: String) throws -> Data {
        var body = Data()

        func appendField(name: String, value: String) {
            body.append("--\(boundary)\r\n".utf8Data)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8Data)
            body.append("\(value)\r\n".utf8Data)
        }

        appendField(name: "model_id", value: "scribe_v2")
        appendField(name: "diarize", value: "true")
        appendField(name: "tag_audio_events", value: "true")

        let audioData = try Data(contentsOf: audioURL)
        body.append("--\(boundary)\r\n".utf8Data)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"audio.m4a\"\r\n".utf8Data)
        body.append("Content-Type: audio/mp4\r\n\r\n".utf8Data)
        body.append(audioData)
        body.append("\r\n".utf8Data)
        body.append("--\(boundary)--\r\n".utf8Data)
        return body
    }
}

private struct ElevenLabsTranscriptResponse: Decodable {
    struct Word: Decodable {
        let text: String
        let start: TimeInterval
        let end: TimeInterval
        let type: String
        let speakerID: String?

        enum CodingKeys: String, CodingKey {
            case text
            case start
            case end
            case type
            case speakerID = "speaker_id"
        }
    }

    let words: [Word]
}

private extension TranscriptWord.Kind {
    init(apiValue: String) {
        switch apiValue {
        case "spacing":
            self = .spacing
        case "audio_event":
            self = .audioEvent
        default:
            self = .word
        }
    }
}
