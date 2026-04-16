import AVFoundation
import Accelerate
import Foundation

actor AudioEnvelopeService {
    enum AnalysisError: LocalizedError {
        case missingAudioTrack
        case unableToStartReader

        var errorDescription: String? {
            switch self {
            case .missingAudioTrack:
                return "The imported file does not contain an audio track."
            case .unableToStartReader:
                return "BuddyCut could not start reading the audio track."
            }
        }
    }

    func analyze(assetURL: URL) async throws -> AudioEnvelopeAnalysis {
        let signpost = BuddyCutTelemetry.audioEnvelope.beginInterval("analyze")
        defer { BuddyCutTelemetry.audioEnvelope.endInterval("analyze", signpost) }

        let asset = AVURLAsset(url: assetURL)

        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard let audioTrack = tracks.first else {
            throw AnalysisError.missingAudioTrack
        }

        let reader = try AVAssetReader(asset: asset)
        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]

        let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: outputSettings)
        output.alwaysCopiesSampleData = false
        reader.add(output)

        guard reader.startReading() else {
            throw AnalysisError.unableToStartReader
        }

        let formatDescriptions = try await audioTrack.load(.formatDescriptions)
        let description = formatDescriptions.first! as CMAudioFormatDescription
        let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(description)!.pointee
        let sampleRate = streamDescription.mSampleRate
        let channels = max(Int(streamDescription.mChannelsPerFrame), 1)
        let windowSize = max(Int(sampleRate * 0.02), 1)
        let hopSize = max(Int(sampleRate * 0.01), 1)

        var rollingBuffer: [Float] = []
        var rollingStart = 0
        var processedSampleCount = 0
        var envelope: [AudioEnvelopeSample] = []

        while reader.status == .reading, let sampleBuffer = output.copyNextSampleBuffer() {
            guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            let dataLength = CMBlockBufferGetDataLength(blockBuffer)
            if dataLength == 0 { continue }

            let floatCount = dataLength / MemoryLayout<Float>.size
            var interleaved = Array(repeating: Float.zero, count: floatCount)
            interleaved.withUnsafeMutableBytes { mutableBytes in
                guard let base = mutableBytes.baseAddress else { return }
                _ = CMBlockBufferCopyDataBytes(blockBuffer, atOffset: 0, dataLength: dataLength, destination: base)
            }

            let mono = downmixToMono(interleaved, channels: channels)
            rollingBuffer.append(contentsOf: mono)

            while rollingBuffer.count - rollingStart >= windowSize {
                let rms: Float = rollingBuffer.withUnsafeBufferPointer { buffer in
                    guard let base = buffer.baseAddress else { return 0 }
                    var result: Float = 0
                    vDSP_rmsqv(base.advanced(by: rollingStart), 1, &result, vDSP_Length(windowSize))
                    return result
                }

                envelope.append(AudioEnvelopeSample(
                    time: Double(processedSampleCount) / sampleRate,
                    rms: rms
                ))

                rollingStart += hopSize
                processedSampleCount += hopSize

                if rollingStart > Int(sampleRate) {
                    rollingBuffer.removeFirst(rollingStart)
                    rollingStart = 0
                }
            }
        }

        if reader.status == .failed, let error = reader.error {
            throw error
        }

        let values = envelope.map(\.rms).sorted()
        let quietCutoff: Float
        if values.isEmpty {
            quietCutoff = 0.001
        } else {
            let floor = values[Int(Double(values.count - 1) * 0.12)]
            let peak = values[Int(Double(values.count - 1) * 0.95)]
            quietCutoff = min(max(floor * 2.4, 0.0008), max(0.0025, peak * 0.08))
        }

        return AudioEnvelopeAnalysis(
            sampleRate: sampleRate,
            windowDuration: 0.02,
            hopDuration: 0.01,
            quietCutoff: quietCutoff,
            samples: envelope
        )
    }

    private func downmixToMono(_ interleaved: [Float], channels: Int) -> [Float] {
        guard channels > 1 else { return interleaved }

        let frameCount = interleaved.count / channels
        var mono = Array(repeating: Float.zero, count: frameCount)
        for frame in 0..<frameCount {
            let offset = frame * channels
            let sum = interleaved[offset..<offset + channels].reduce(Float.zero, +)
            mono[frame] = sum / Float(channels)
        }
        return mono
    }
}
