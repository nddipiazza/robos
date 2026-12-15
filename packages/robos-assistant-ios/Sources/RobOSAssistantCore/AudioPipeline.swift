import Foundation

public struct DecodedWav: Equatable {
    public let pcm16le: Data
    public let sampleRate: Int
    public let channels: Int
    public let bitsPerSample: Int
    public let durationMs: Int64
}

public enum WavCodec {
    public static func encodePcm16Mono(pcm16le: Data, sampleRate: Int = 16000) -> Data {
        let byteRate = UInt32(sampleRate * 2)
        let dataSize = UInt32(pcm16le.count)
        var out = Data(capacity: 44 + pcm16le.count)
        out.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        out.appendUInt32LE(36 &+ dataSize)
        out.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        out.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        out.appendUInt32LE(16)
        out.appendUInt16LE(1) // PCM
        out.appendUInt16LE(1) // Mono
        out.appendUInt32LE(UInt32(sampleRate))
        out.appendUInt32LE(byteRate)
        out.appendUInt16LE(2) // blockAlign
        out.appendUInt16LE(16) // bitsPerSample
        out.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        out.appendUInt32LE(dataSize)
        out.append(pcm16le)
        return out
    }

    public static func buildStreamingWavHeader(sampleRate: Int = 16000) -> Data {
        let byteRate = UInt32(sampleRate * 2)
        var out = Data(capacity: 44)
        out.append(contentsOf: [0x52, 0x49, 0x46, 0x46])
        out.appendUInt32LE(0x7FFFFFFF)
        out.append(contentsOf: [0x57, 0x41, 0x56, 0x45])
        out.append(contentsOf: [0x66, 0x6D, 0x74, 0x20])
        out.appendUInt32LE(16)
        out.appendUInt16LE(1)
        out.appendUInt16LE(1)
        out.appendUInt32LE(UInt32(sampleRate))
        out.appendUInt32LE(byteRate)
        out.appendUInt16LE(2)
        out.appendUInt16LE(16)
        out.append(contentsOf: [0x64, 0x61, 0x74, 0x61])
        out.appendUInt32LE(0x7FFFFFFF - 36)
        return out
    }

    public static func synthesizeChimeWav(sampleRate: Int = 16000) -> Data {
        let durMs = 150
        let totalSamples = (sampleRate * durMs) / 1000
        var pcm = Data(capacity: totalSamples * 2)
        for n in 0..<totalSamples {
            let t = Double(n) / Double(sampleRate)
            let freq = n < totalSamples / 2 ? 740.0 : 1046.5
            let env = sin(Double.pi * Double(n) / Double(totalSamples))
            let v = Int16(max(-32767.0, min(32767.0, sin(2.0 * Double.pi * freq * t) * 9000.0 * env)))
            pcm.appendInt16LE(v)
        }
        return encodePcm16Mono(pcm16le: pcm, sampleRate: sampleRate)
    }

    public static func decodeWav(_ wavBytes: Data) -> DecodedWav? {
        guard wavBytes.count >= 44 else { return nil }
        guard String(data: wavBytes.subdata(in: 0..<4), encoding: .ascii) == "RIFF",
              String(data: wavBytes.subdata(in: 8..<12), encoding: .ascii) == "WAVE" else {
            return nil
        }
        var offset = 12
        var channels = 1
        var sampleRate = 16000
        var bitsPerSample = 16

        while offset <= wavBytes.count - 8 {
            let chunkId = String(data: wavBytes.subdata(in: offset..<(offset + 4)), encoding: .ascii) ?? ""
            let chunkSize = Int(wavBytes.readUInt32LE(at: offset + 4))
            let payloadStart = offset + 8
            if chunkId == "fmt " && payloadStart + 16 <= wavBytes.count {
                channels = max(1, Int(wavBytes.readUInt16LE(at: payloadStart + 2)))
                sampleRate = max(8000, Int(wavBytes.readUInt32LE(at: payloadStart + 4)))
                bitsPerSample = max(8, Int(wavBytes.readUInt16LE(at: payloadStart + 14)))
            } else if chunkId == "data" {
                let remaining = max(0, wavBytes.count - payloadStart)
                let safeLen = (chunkSize > 0 && chunkSize <= remaining) ? chunkSize : remaining
                let pcm = wavBytes.subdata(in: payloadStart..<(payloadStart + safeLen))
                let bytesPerSecond = max(1, sampleRate * channels * (bitsPerSample / 8))
                let durationMs = (Int64(pcm.count) * 1000) / Int64(bytesPerSecond)
                return DecodedWav(
                    pcm16le: pcm,
                    sampleRate: sampleRate,
                    channels: channels,
                    bitsPerSample: bitsPerSample,
                    durationMs: durationMs
                )
            }
            if chunkSize <= 0 { break }
            offset = payloadStart + chunkSize + (chunkSize & 1)
        }
        return nil
    }
}

private extension Data {
    mutating func appendUInt16LE(_ v: UInt16) {
        var le = v.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendInt16LE(_ v: Int16) {
        var le = v.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendUInt32LE(_ v: UInt32) {
        var le = v.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    func readUInt16LE(at offset: Int) -> UInt16 {
        let b0 = UInt16(self[startIndex + offset])
        let b1 = UInt16(self[startIndex + offset + 1]) << 8
        return b0 | b1
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        let b0 = UInt32(self[startIndex + offset])
        let b1 = UInt32(self[startIndex + offset + 1]) << 8
        let b2 = UInt32(self[startIndex + offset + 2]) << 16
        let b3 = UInt32(self[startIndex + offset + 3]) << 24
        return b0 | b1 | b2 | b3
    }
}

public struct FrameLevelTelemetry: Equatable, Sendable {
    public let speechActive: Bool
    public let inUtterance: Bool
    public let rmsDbFs: Float
    public let peakDbFs: Float
    public let noiseFloorDbFs: Float
    public let bars: [Float]
}

public struct CapturedUtterance: Equatable, Sendable {
    public let pcm16le: Data
    public let sampleRate: Int
    public let durationMs: Int64
    public let peakDbFs: Float
    public let startedEpochMs: Int64
    public let endedEpochMs: Int64
}

public final class AdaptiveVadSegmenter: @unchecked Sendable {
    private let lock = NSLock()
    public let sampleRate: Int
    public var sensitivity: Int
    public var silenceHangMs: Int
    public var maxClipSeconds: Int

    private var preRollRing: [UInt8]
    private var preRollWritePos: Int = 0
    private var preRollFilled: Int = 0

    private var noiseFloorRms: Float = 0.008
    private var windowMinRms: Float = 1.0
    private var windowAccumMs: Int64 = 0
    private var inUtteranceState: Bool = false
    private var utteranceStartedEpochMs: Int64 = 0
    private var utteranceSpeechFrames: Int = 0
    private var silenceAccumulatedMs: Int64 = 0
    private var utterancePeakLinear: Float = 0.0001
    private var activeBuffer = Data()
    private var rollingBars: [Float] = Array(repeating: 0.04, count: 16)
    private var barWriteIdx: Int = 0

    public init(
        sampleRate: Int = 16000,
        sensitivity: Int = 60,
        silenceHangMs: Int = 1050,
        preRollMs: Int = 400,
        maxClipSeconds: Int = 45
    ) {
        self.sampleRate = sampleRate
        self.sensitivity = min(100, max(1, sensitivity))
        self.silenceHangMs = min(4000, max(200, silenceHangMs))
        self.maxClipSeconds = min(300, max(10, maxClipSeconds))
        let cap = ((sampleRate * 2 * min(1500, max(200, preRollMs))) / 1000) & ~1
        self.preRollRing = Array(repeating: 0, count: max(3200, cap))
    }

    public static func linearToDbFs(_ linear: Float) -> Float {
        if linear <= 0.0000316 { return -90 }
        let db = Float(20.0 * log10(Double(linear)))
        return min(0, max(-90, db))
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        inUtteranceState = false
        utteranceSpeechFrames = 0
        silenceAccumulatedMs = 0
        utterancePeakLinear = 0.0001
        activeBuffer.removeAll(keepingCapacity: true)
        preRollWritePos = 0
        preRollFilled = 0
    }

    public func updateTuning(sensitivity: Int, silenceHangMs: Int, maxClipSeconds: Int) {
        lock.lock()
        defer { lock.unlock() }
        self.sensitivity = min(100, max(1, sensitivity))
        self.silenceHangMs = min(4000, max(200, silenceHangMs))
        self.maxClipSeconds = min(300, max(10, maxClipSeconds))
    }

    public func processPcm16Le(
        _ pcm: Data,
        nowEpochMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        earlyFinalizeHint: Bool = false,
        onUtteranceComplete: (CapturedUtterance) -> Void
    ) -> FrameLevelTelemetry {
        lock.lock()
        let validBytes = pcm.count & ~1
        if validBytes <= 0 {
            let snap = FrameLevelTelemetry(
                speechActive: false,
                inUtterance: inUtteranceState,
                rmsDbFs: -90,
                peakDbFs: -90,
                noiseFloorDbFs: Self.linearToDbFs(noiseFloorRms),
                bars: snapshotBarsLocked()
            )
            lock.unlock()
            return snap
        }

        let sampleCount = validBytes / 2
        var sumSq: Double = 0
        var peak: Float = 0.00001

        pcm.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            var i = 0
            while i < validBytes {
                let lo = UInt16(base[i])
                let hi = UInt16(base[i + 1]) << 8
                let sample = Int16(bitPattern: lo | hi)
                let norm = abs(Float(sample)) / 32768.0
                if norm > peak { peak = norm }
                sumSq += Double(norm * norm)
                i += 2
            }
        }

        let rms = Float(sqrt(sumSq / Double(max(1, sampleCount))))
        let frameDurationMs = max(Int64(1), (Int64(sampleCount) * 1000) / Int64(sampleRate))
        let sensNorm = Float(100 - min(100, max(1, sensitivity))) / 100.0
        let minSpeechRms: Float = 0.008 + sensNorm * 0.040
        let dynamicThreshold = max(minSpeechRms, noiseFloorRms * (2.2 + sensNorm * 2.1) + 0.006)
        let speechActive = rms >= dynamicThreshold

        // Track 1.2-second rolling minimum RMS so steady room noise (fan / HVAC / distant TV)
        // adapts noiseFloorRms upward even if inUtteranceState started early, preventing 45s stuck clips.
        if rms < windowMinRms { windowMinRms = rms }
        windowAccumMs += frameDurationMs
        if windowAccumMs >= 1200 {
            let clampedMin = min(0.12, max(0.0015, windowMinRms))
            noiseFloorRms = min(0.12, max(0.0015, 0.65 * noiseFloorRms + 0.35 * clampedMin))
            windowMinRms = 1.0
            windowAccumMs = 0
        } else if !speechActive && !inUtteranceState && rms < 0.09 {
            noiseFloorRms = min(0.12, max(0.0015, 0.94 * noiseFloorRms + 0.06 * rms))
        }

        let barVal = min(1.0, max(0.04, (Self.linearToDbFs(rms) + 65.0) / 55.0))
        rollingBars[barWriteIdx] = barVal
        barWriteIdx = (barWriteIdx + 1) % rollingBars.count

        var completed: CapturedUtterance? = nil
        let slice = pcm.prefix(validBytes)

        if !inUtteranceState {
            if speechActive {
                inUtteranceState = true
                utteranceSpeechFrames = 1
                silenceAccumulatedMs = 0
                utterancePeakLinear = peak
                activeBuffer.removeAll(keepingCapacity: true)
                let preRollBytes = drainPreRollLocked()
                let preRollDurationMs = (Int64(preRollBytes.count) * 1000) / Int64(sampleRate * 2)
                utteranceStartedEpochMs = nowEpochMs - preRollDurationMs
                if !preRollBytes.isEmpty {
                    activeBuffer.append(preRollBytes)
                }
                activeBuffer.append(slice)
            } else {
                appendPreRollLocked(slice)
            }
        } else {
            activeBuffer.append(slice)
            if peak > utterancePeakLinear { utterancePeakLinear = peak }
            if speechActive {
                utteranceSpeechFrames += 1
                silenceAccumulatedMs = 0
            } else {
                silenceAccumulatedMs += frameDurationMs
            }

            let totalDurationMs = (Int64(activeBuffer.count) * 1000) / Int64(sampleRate * 2)
            let maxDurationMs = Int64(maxClipSeconds) * 1000
            let fastWakeCut = earlyFinalizeHint && silenceAccumulatedMs >= 300 && (300...1750).contains(totalDurationMs)

            if fastWakeCut || silenceAccumulatedMs >= Int64(silenceHangMs) || totalDurationMs >= maxDurationMs {
                let capturedBytes = activeBuffer
                let hadRealSpeech = utteranceSpeechFrames >= 2 && totalDurationMs >= 280
                let startMs = utteranceStartedEpochMs
                let peakDb = Self.linearToDbFs(utterancePeakLinear)

                inUtteranceState = false
                utteranceSpeechFrames = 0
                silenceAccumulatedMs = 0
                utterancePeakLinear = 0.0001
                activeBuffer.removeAll(keepingCapacity: true)

                if hadRealSpeech {
                    completed = CapturedUtterance(
                        pcm16le: capturedBytes,
                        sampleRate: sampleRate,
                        durationMs: totalDurationMs,
                        peakDbFs: peakDb,
                        startedEpochMs: startMs,
                        endedEpochMs: nowEpochMs
                    )
                }
            }
        }

        let telemetry = FrameLevelTelemetry(
            speechActive: speechActive,
            inUtterance: inUtteranceState,
            rmsDbFs: Self.linearToDbFs(rms),
            peakDbFs: Self.linearToDbFs(peak),
            noiseFloorDbFs: Self.linearToDbFs(noiseFloorRms),
            bars: snapshotBarsLocked()
        )
        lock.unlock()

        if let completed = completed {
            onUtteranceComplete(completed)
        }
        return telemetry
    }

    public func flushActiveUtterance(nowEpochMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> CapturedUtterance? {
        lock.lock()
        defer { lock.unlock() }
        guard inUtteranceState, !activeBuffer.isEmpty else { return nil }
        let capturedBytes = activeBuffer
        let totalDurationMs = (Int64(capturedBytes.count) * 1000) / Int64(sampleRate * 2)
        let hadRealSpeech = utteranceSpeechFrames >= 2 && totalDurationMs >= 280
        let startMs = utteranceStartedEpochMs
        let peakDb = Self.linearToDbFs(utterancePeakLinear)

        inUtteranceState = false
        utteranceSpeechFrames = 0
        silenceAccumulatedMs = 0
        utterancePeakLinear = 0.0001
        activeBuffer.removeAll(keepingCapacity: true)

        guard hadRealSpeech else { return nil }
        return CapturedUtterance(
            pcm16le: capturedBytes,
            sampleRate: sampleRate,
            durationMs: totalDurationMs,
            peakDbFs: peakDb,
            startedEpochMs: startMs,
            endedEpochMs: nowEpochMs
        )
    }

    private func appendPreRollLocked(_ bytes: Data) {
        let cap = preRollRing.count
        guard cap > 0 else { return }
        let count = min(bytes.count, cap)
        let startIdx = bytes.count - count
        for offset in 0..<count {
            preRollRing[preRollWritePos] = bytes[bytes.startIndex + startIdx + offset]
            preRollWritePos = (preRollWritePos + 1) % cap
        }
        preRollFilled = min(cap, preRollFilled + count)
    }

    private func drainPreRollLocked() -> Data {
        guard preRollFilled > 0 else { return Data() }
        let cap = preRollRing.count
        var out = Data(count: preRollFilled)
        let start = (preRollFilled == cap) ? preRollWritePos : 0
        for i in 0..<preRollFilled {
            out[i] = preRollRing[(start + i) % cap]
        }
        preRollWritePos = 0
        preRollFilled = 0
        return out
    }

    private func snapshotBarsLocked() -> [Float] {
        var out: [Float] = []
        out.reserveCapacity(rollingBars.count)
        for k in 0..<rollingBars.count {
            out.append(rollingBars[(barWriteIdx + k) % rollingBars.count])
        }
        return out
    }
}

public struct WakeWordMatch: Equatable {
    public let matched: Bool
    public let trigger: String
    public let query: String

    public init(matched: Bool, trigger: String = "", query: String = "") {
        self.matched = matched
        self.trigger = trigger
        self.query = query
    }

    public var isGreetingOnly: Bool {
        guard matched else { return false }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return true }
        let pattern = "^(?:hi|hello|hey|howdy|what'?s\\s+up|there)[!.?\\s]*$"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return false
        }
        let range = NSRange(q.startIndex..<q.endIndex, in: q)
        return regex.firstMatch(in: q, options: [], range: range) != nil
    }
}

public enum WakeWordParser {
    // Anchored at start of utterance OR after sentence punctuation (. ! ?) for bare "Commander",
    // and anywhere as an explicit greeting address ("hello/hey/hi/ok/okay/yo/what's up Commander").
    private static let anchoredPatterns: [String] = [
        "^(?:(?:and|um|uh|so|well|oh|yeah|yes)[,.\\s]+)?(?:hello|hey|hi|ok|okay|yo|what'?s\\s+up)[,\\s.-]*commander\\b",
        "^(?:(?:and|um|uh|so|well|oh|yeah|yes)[,.\\s]+)?commander\\b",
    ]

    private static let inlineGreetingPattern =
        "\\b(?:hello|hey|hi|ok|okay|yo|what'?s\\s+up)[,\\s.-]+commander\\b"

    private static func trimLeadingPunctuation(_ s: String, trimChars: CharacterSet) -> String {
        var idx = s.startIndex
        while idx < s.endIndex, let scalar = s[idx].unicodeScalars.first, trimChars.contains(scalar) {
            idx = s.index(after: idx)
        }
        return String(s[idx...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripRepeatedWakePrefix(_ query: String, trimChars: CharacterSet) -> String {
        var current = trimLeadingPunctuation(query, trimChars: trimChars)
        for _ in 0..<3 {
            var stripped = false
            for pat in anchoredPatterns {
                guard let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) else { continue }
                let range = NSRange(current.startIndex..<current.endIndex, in: current)
                if let m = regex.firstMatch(in: current, options: [], range: range),
                   let sr = Range(m.range, in: current) {
                    let next = trimLeadingPunctuation(String(current[sr.upperBound...]), trimChars: trimChars)
                    if !next.isEmpty {
                        current = next
                        stripped = true
                        break
                    }
                }
            }
            if !stripped { break }
        }
        return current
    }

    public static func parse(_ text: String) -> WakeWordMatch {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return WakeWordMatch(matched: false) }
        let trimChars = CharacterSet(charactersIn: ",.!?:;- \t\n")

        // Split multi-sentence transcripts on sentence punctuation (. ! ?) and prefer the latest actionable command
        var segments: [String] = [trimmed]
        if let splitRegex = try? NSRegularExpression(pattern: "[.!?]+\\s+", options: []) {
            let ns = trimmed as NSString
            var lastIdx = 0
            let matches = splitRegex.matches(in: trimmed, options: [], range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                var parts: [String] = []
                for m in matches {
                    let part = ns.substring(with: NSRange(location: lastIdx, length: m.range.location - lastIdx)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !part.isEmpty { parts.append(part) }
                    lastIdx = m.range.location + m.range.length
                }
                if lastIdx < ns.length {
                    let tail = ns.substring(from: lastIdx).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !tail.isEmpty { parts.append(tail) }
                }
                if parts.count > 1 {
                    segments = parts.reversed() + [trimmed]
                }
            }
        }

        var fallbackGreetingMatch: WakeWordMatch? = nil

        for seg in segments {
            for pat in anchoredPatterns {
                guard let regex = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) else { continue }
                let fullRange = NSRange(seg.startIndex..<seg.endIndex, in: seg)
                if let match = regex.firstMatch(in: seg, options: [], range: fullRange),
                   let swiftRange = Range(match.range, in: seg) {
                    let rawTrigger = String(seg[swiftRange]).trimmingCharacters(in: trimChars)
                    let rawRemainder = trimLeadingPunctuation(String(seg[swiftRange.upperBound...]), trimChars: trimChars)
                    let cleanQuery = stripRepeatedWakePrefix(rawRemainder, trimChars: trimChars)
                    let candidate = WakeWordMatch(matched: true, trigger: rawTrigger, query: cleanQuery)
                    if !candidate.isGreetingOnly {
                        return candidate
                    }
                    if fallbackGreetingMatch == nil {
                        fallbackGreetingMatch = candidate
                    }
                }
            }
        }

        // Also match explicit inline greeting address ("... hello Commander what's the status?")
        if let inlineRegex = try? NSRegularExpression(pattern: inlineGreetingPattern, options: [.caseInsensitive]) {
            let fullRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            let allMatches = inlineRegex.matches(in: trimmed, options: [], range: fullRange)
            for m in allMatches.reversed() {
                if let swiftRange = Range(m.range, in: trimmed) {
                    let rawTrigger = String(trimmed[swiftRange]).trimmingCharacters(in: trimChars)
                    let rawRemainder = trimLeadingPunctuation(String(trimmed[swiftRange.upperBound...]), trimChars: trimChars)
                    let cleanQuery = stripRepeatedWakePrefix(rawRemainder, trimChars: trimChars)
                    let candidate = WakeWordMatch(matched: true, trigger: rawTrigger, query: cleanQuery)
                    if !candidate.isGreetingOnly {
                        return candidate
                    }
                    if fallbackGreetingMatch == nil {
                        fallbackGreetingMatch = candidate
                    }
                }
            }
        }

        return fallbackGreetingMatch ?? WakeWordMatch(matched: false)
    }
}

public struct ArchiveStats: Equatable {
    public let totalRecordings: Int
    public let totalBytes: Int64
    public let actionsExecutedCount: Int
    public let offlineRecordedCommandsCount: Int
}

public final class RecordingArchiveStore: @unchecked Sendable {
    private let lock = NSLock()
    private let rootDir: URL
    private let wavDir: URL
    private let indexFile: URL
    private var entries: [AudioRecordingEntry] = []

    public init(rootDir: URL) {
        self.rootDir = rootDir
        self.wavDir = rootDir.appendingPathComponent("wav", isDirectory: true)
        self.indexFile = rootDir.appendingPathComponent("recordings-index.json")
        try? FileManager.default.createDirectory(at: wavDir, withIntermediateDirectories: true)
        loadFromDisk()
    }

    private func loadFromDisk() {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
        guard FileManager.default.fileExists(atPath: indexFile.path),
              let data = try? Data(contentsOf: indexFile),
              let loaded = try? JSONDecoder().decode([AudioRecordingEntry].self, from: data) else {
            return
        }
        entries = loaded.filter {
            FileManager.default.fileExists(atPath: wavDir.appendingPathComponent($0.wavFileName).path)
        }
    }

    private func persistIndexLocked() {
        try? FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: indexFile, options: .atomic)
    }

    @discardableResult
    public func saveRecording(
        wavBytes: Data,
        entryWithoutSize: AudioRecordingEntry,
        maxClips: Int = 500,
        maxMb: Int = 512
    ) -> AudioRecordingEntry {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.createDirectory(at: wavDir, withIntermediateDirectories: true)
        let wavURL = wavDir.appendingPathComponent(entryWithoutSize.wavFileName)
        try? wavBytes.write(to: wavURL, options: .atomic)
        var saved = entryWithoutSize
        saved.sizeBytes = Int64(wavBytes.count)
        entries.removeAll { $0.id == saved.id }
        entries.insert(saved, at: 0)
        pruneLocked(maxClips: maxClips, maxBytes: Int64(maxMb) * 1024 * 1024)
        persistIndexLocked()
        return saved
    }

    @discardableResult
    public func updateRecording(id: String, transform: (AudioRecordingEntry) -> AudioRecordingEntry) -> AudioRecordingEntry? {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return nil }
        let updated = transform(entries[idx])
        entries[idx] = updated
        persistIndexLocked()
        return updated
    }

    public func getRecording(id: String) -> AudioRecordingEntry? {
        lock.lock()
        defer { lock.unlock() }
        return entries.first(where: { $0.id == id })
    }

    public func getWavURL(idOrFileName: String) -> URL? {
        lock.lock()
        defer { lock.unlock() }
        let clean = idOrFileName.hasSuffix(".wav") ? String(idOrFileName.dropLast(4)) : idOrFileName
        guard let entry = entries.first(where: { $0.id == clean || $0.wavFileName == idOrFileName }) else {
            return nil
        }
        let url = wavDir.appendingPathComponent(entry.wavFileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func list(query: String = "", filter: RecordingFilter = .ALL, limit: Int = 250) -> [AudioRecordingEntry] {
        lock.lock()
        let snap = entries
        lock.unlock()

        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cap = min(2000, max(1, limit))
        var result: [AudioRecordingEntry] = []
        for item in snap {
            let matchesFilter: Bool
            switch filter {
            case .ALL: matchesFilter = true
            case .IDENTIFIED_SPEAKERS: matchesFilter = !item.speakerName.isEmpty
            case .WAKE_COMMANDS: matchesFilter = item.wakeWordDetected
            case .ACTIONS_EXECUTED: matchesFilter = item.actionStatus == .ACTION_EXECUTED
            case .OFFLINE_ONLY: matchesFilter = item.actionStatus == .SERVER_OFFLINE_RECORDED_ONLY
            }
            if !matchesFilter { continue }
            if !q.isEmpty {
                let hay = "\(item.transcript) \(item.speakerName) \(item.assistantReply) \(item.actionSummary) \(item.room)".lowercased()
                if !hay.contains(q) { continue }
            }
            result.append(item)
            if result.count >= cap { break }
        }
        return result
    }

    @discardableResult
    public func delete(id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return false }
        let removed = entries.remove(at: idx)
        try? FileManager.default.removeItem(at: wavDir.appendingPathComponent(removed.wavFileName))
        persistIndexLocked()
        return true
    }

    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        for item in entries {
            try? FileManager.default.removeItem(at: wavDir.appendingPathComponent(item.wavFileName))
        }
        entries.removeAll()
        persistIndexLocked()
    }

    public func stats() -> ArchiveStats {
        lock.lock()
        defer { lock.unlock() }
        var totalBytes: Int64 = 0
        var actionsCount = 0
        var offlineWakeCount = 0
        for e in entries {
            totalBytes += e.sizeBytes
            if e.actionStatus == .ACTION_EXECUTED { actionsCount += 1 }
            if e.actionStatus == .SERVER_OFFLINE_RECORDED_ONLY { offlineWakeCount += 1 }
        }
        return ArchiveStats(
            totalRecordings: entries.count,
            totalBytes: totalBytes,
            actionsExecutedCount: actionsCount,
            offlineRecordedCommandsCount: offlineWakeCount
        )
    }

    public func enforceRetention(maxClips: Int, maxMb: Int) {
        lock.lock()
        defer { lock.unlock() }
        pruneLocked(maxClips: maxClips, maxBytes: Int64(maxMb) * 1024 * 1024)
        persistIndexLocked()
    }

    private func pruneLocked(maxClips: Int, maxBytes: Int64) {
        let safeClips = max(1, maxClips)
        let safeBytes = max(Int64(64 * 1024), maxBytes)
        while entries.count > safeClips {
            let oldest = entries.removeLast()
            try? FileManager.default.removeItem(at: wavDir.appendingPathComponent(oldest.wavFileName))
        }
        var sumBytes = entries.reduce(Int64(0)) { $0 + $1.sizeBytes }
        while entries.count > 1 && sumBytes > safeBytes {
            let oldest = entries.removeLast()
            sumBytes -= oldest.sizeBytes
            try? FileManager.default.removeItem(at: wavDir.appendingPathComponent(oldest.wavFileName))
        }
    }
}

public final class LiveAudioHub: @unchecked Sendable {
    private let lock = NSLock()
    private var pcmListeners: [UUID: (Data) -> Bool] = [:]
    private var sseListeners: [UUID: (String) -> Bool] = [:]

    public init() {}

    public var activeAudioListeners: Int {
        lock.lock()
        defer { lock.unlock() }
        return pcmListeners.count
    }

    @discardableResult
    public func addPcmListener(_ cb: @escaping (Data) -> Bool) -> UUID {
        let id = UUID()
        lock.lock()
        pcmListeners[id] = cb
        lock.unlock()
        return id
    }

    public func removePcmListener(_ id: UUID) {
        lock.lock()
        pcmListeners.removeValue(forKey: id)
        lock.unlock()
    }

    public func publishPcm(_ data: Data) {
        lock.lock()
        let current = pcmListeners
        lock.unlock()
        guard !current.isEmpty else { return }
        for (id, cb) in current {
            if !cb(data) {
                removePcmListener(id)
            }
        }
    }

    @discardableResult
    public func addSseListener(_ cb: @escaping (String) -> Bool) -> UUID {
        let id = UUID()
        lock.lock()
        sseListeners[id] = cb
        lock.unlock()
        return id
    }

    public func removeSseListener(_ id: UUID) {
        lock.lock()
        sseListeners.removeValue(forKey: id)
        lock.unlock()
    }

    public func publishSseJson(_ json: String) {
        lock.lock()
        let current = sseListeners
        lock.unlock()
        guard !current.isEmpty else { return }
        for (id, cb) in current {
            if !cb(json) {
                removeSseListener(id)
            }
        }
    }
}
