// AnamAudioPCMEncoder.swift
// LayRuna — Decode ElevenLabs MPEG output to PCM s16le 16 kHz mono for Anam passthrough.

import AVFoundation
import Foundation

enum AnamAudioPCMEncoder {
    /// Converts ElevenLabs TTS MPEG (MP3) data to little-endian 16-bit PCM at 16 kHz mono.
    nonisolated static func pcmS16le16kMono(fromMPEGData data: Data) throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("anam-el-\(UUID().uuidString).mp3")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let file = try AVAudioFile(forReading: url)
        let inputFormat = file.processingFormat

        guard let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
        ) else {
            throw NSError(domain: "AnamAudioPCMEncoder", code: 1, userInfo: [NSLocalizedDescriptionKey: "output AVAudioFormat"])
        }

        guard let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            throw NSError(domain: "AnamAudioPCMEncoder", code: 2, userInfo: [NSLocalizedDescriptionKey: "AVAudioConverter"])
        }

        let frameCount = AVAudioFrameCount(file.length)
        guard frameCount > 0,
              let inputBuffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: frameCount) else {
            throw NSError(domain: "AnamAudioPCMEncoder", code: 3, userInfo: [NSLocalizedDescriptionKey: "input buffer"])
        }
        try file.read(into: inputBuffer)

        let ratio = outputFormat.sampleRate / inputFormat.sampleRate
        let outCapacity = AVAudioFrameCount(ceil(Double(inputBuffer.frameLength) * ratio)) + 4096
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: outCapacity) else {
            throw NSError(domain: "AnamAudioPCMEncoder", code: 4, userInfo: [NSLocalizedDescriptionKey: "output buffer"])
        }

        var error: NSError?
        var inputProvided = false
        let inputBlock: AVAudioConverterInputBlock = { _, outStatus in
            if !inputProvided {
                inputProvided = true
                outStatus.pointee = .haveData
                return inputBuffer
            }
            outStatus.pointee = .endOfStream
            return nil
        }

        var outputData = Data()
        while true {
            outputBuffer.frameLength = 0
            _ = converter.convert(to: outputBuffer, error: &error, withInputFrom: inputBlock)
            if let error {
                throw error
            }
            let frames = Int(outputBuffer.frameLength)
            if frames == 0 {
                break
            }
            guard let ch0 = outputBuffer.int16ChannelData else { break }
            outputData.append(UnsafeBufferPointer(start: ch0, count: frames))
        }

        return outputData
    }
}
