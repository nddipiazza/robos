import XCTest
import Foundation
@testable import RobOSAssistantCore

final class RobOSAssistantCoreTests: XCTestCase {
    func testWavCodecRoundTripAndStreamingHeader() {
        var pcm = Data(capacity: 3200)
        for i in 0..<1600 {
            let s = Int16((i % 200) * 100 - 10000)
            var le = s.littleEndian
            Swift.withUnsafeBytes(of: &le) { pcm.append(contentsOf: $0) }
        }
        let wav = WavCodec.encodePcm16Mono(pcm16le: pcm, sampleRate: 16000)
        XCTAssertEqual(wav.count, 44 + 3200)

        let decoded = WavCodec.decodeWav(wav)
        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?.sampleRate, 16000)
        XCTAssertEqual(decoded?.channels, 1)
        XCTAssertEqual(decoded?.bitsPerSample, 16)
        XCTAssertEqual(decoded?.durationMs, 100)
        XCTAssertEqual(decoded?.pcm16le, pcm)

        let streamHead = WavCodec.buildStreamingWavHeader(sampleRate: 16000)
        XCTAssertEqual(streamHead.count, 44)
        XCTAssertEqual(String(data: streamHead.subdata(in: 0..<4), encoding: .ascii), "RIFF")
    }

    func testWakeWordParserAnchoredMatching() {
        let m1 = WakeWordParser.parse("Commander, what is the system status?")
        XCTAssertTrue(m1.matched)
        XCTAssertFalse(m1.isGreetingOnly)
        XCTAssertEqual(m1.query, "what is the system status?")

        let m2 = WakeWordParser.parse("Hey Commander!")
        XCTAssertTrue(m2.matched)
        XCTAssertTrue(m2.isGreetingOnly)

        let m3 = WakeWordParser.parse("The space commander entered the room")
        XCTAssertFalse(m3.matched)

        // Multi-sentence & repeated-greeting recovery ("Yeah, it is. What's up commander hello Commander what's the status?")
        let m4 = WakeWordParser.parse("Yeah, it is. What's up commander hello Commander what's the status?")
        XCTAssertTrue(m4.matched)
        XCTAssertFalse(m4.isGreetingOnly)
        XCTAssertEqual(m4.query, "what's the status?")
    }

    func testAdaptiveVadFlushAndNoisyRoomFloorAdaptation() {
        let vad = AdaptiveVadSegmenter(sampleRate: 16000, sensitivity: 60, silenceHangMs: 600, preRollMs: 200, maxClipSeconds: 45)
        var loudFrame = Data(capacity: 3200)
        var steadyRoomFrame = Data(capacity: 3200)
        for i in 0..<1600 {
            let vLoud: Int16 = (i % 2 == 0) ? 11000 : -11000
            var leLoud = vLoud.littleEndian
            Swift.withUnsafeBytes(of: &leLoud) { loudFrame.append(contentsOf: $0) }

            let vRoom: Int16 = (i % 2 == 0) ? 1400 : -1400 // ~ -27 dBFS steady room noise
            var leRoom = vRoom.littleEndian
            Swift.withUnsafeBytes(of: &leRoom) { steadyRoomFrame.append(contentsOf: $0) }
        }

        var t: Int64 = 1000
        for _ in 0..<4 {
            _ = vad.processPcm16Le(loudFrame, nowEpochMs: t) { _ in }
            t += 100
        }
        let flushed = vad.flushActiveUtterance(nowEpochMs: t)
        XCTAssertNotNil(flushed)
        XCTAssertGreaterThanOrEqual(flushed?.durationMs ?? 0, 350)

        // Feed steady room noise — noise floor adapts upward and ends any stuck utterance well before 45s
        var autoFinalized = 0
        for _ in 0..<40 {
            _ = vad.processPcm16Le(steadyRoomFrame, nowEpochMs: t) { _ in autoFinalized += 1 }
            t += 100
        }
        let lastTel = vad.processPcm16Le(steadyRoomFrame, nowEpochMs: t) { _ in }
        XCTAssertFalse(lastTel.speechActive)
    }

    func testCommanderCheatsheetCatalogCompleteness() {
        XCTAssertEqual(CommanderCheatsheetCatalog.sections.count, 16)
        let sum = CommanderCheatsheetCatalog.sections.reduce(0) { $0 + $1.items.count }
        XCTAssertEqual(sum, 775)
        XCTAssertEqual(CommanderCheatsheetCatalog.totalCommandCount, 775)

        let grocery = CommanderCheatsheetCatalog.filter(query: "grocery")
        XCTAssertFalse(grocery.isEmpty)
        let byNumber = CommanderCheatsheetCatalog.filter(query: "14")
        XCTAssertEqual(byNumber.first?.items.first?.phrase, "what time is it")
    }

    func testAdaptiveVadSegmenterPreRollAndUtteranceCapture() {
        let vad = AdaptiveVadSegmenter(sampleRate: 16000, sensitivity: 65, silenceHangMs: 300, preRollMs: 200, maxClipSeconds: 10)
        let silenceFrame = Data(count: 3200) // 100ms @ 16kHz 16-bit mono
        var loudFrame = Data(capacity: 3200)
        for i in 0..<1600 {
            let v: Int16 = (i % 2 == 0) ? 12000 : -12000
            var le = v.littleEndian
            Swift.withUnsafeBytes(of: &le) { loudFrame.append(contentsOf: $0) }
        }

        var captured: [CapturedUtterance] = []
        var t: Int64 = 1000
        // 2 frames of pre-roll silence (200ms)
        for _ in 0..<2 {
            _ = vad.processPcm16Le(silenceFrame, nowEpochMs: t) { captured.append($0) }
            t += 100
        }
        // 4 frames of loud speech (400ms)
        for _ in 0..<4 {
            let tel = vad.processPcm16Le(loudFrame, nowEpochMs: t) { captured.append($0) }
            XCTAssertTrue(tel.speechActive)
            t += 100
        }
        // 4 frames of trailing silence (400ms >= 300ms hang)
        for _ in 0..<4 {
            _ = vad.processPcm16Le(silenceFrame, nowEpochMs: t) { captured.append($0) }
            t += 100
        }

        XCTAssertEqual(captured.count, 1)
        // 200ms pre-roll + 400ms speech + 300ms silence = 900ms
        XCTAssertGreaterThanOrEqual(captured[0].durationMs, 800)
    }

    func testRecordingArchiveStoreFiltersAndRetention() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("robos-ios-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = RecordingArchiveStore(rootDir: tmpDir)
        let wav = WavCodec.encodePcm16Mono(pcm16le: Data(count: 1600), sampleRate: 16000)

        for idx in 1...4 {
            let entry = AudioRecordingEntry(
                id: "clip-\(idx)",
                createdAtIso: "2026-12-15T12:00:0\(idx)Z",
                epochMs: Int64(idx * 1000),
                room: "Office",
                assistantName: "RobOS Voice Assistant",
                wavFileName: "clip-\(idx).wav",
                durationMs: 500,
                peakDbFs: -10,
                transcript: idx == 4 ? "Commander, list my Smart TVs" : "Ambient speech \(idx)",
                wakeWordDetected: idx == 4,
                actionStatus: idx == 4 ? .ACTION_EXECUTED : .AMBIENT_RECORDED,
                speakerName: idx == 4 ? "Nick" : ""
            )
            store.saveRecording(wavBytes: wav, entryWithoutSize: entry, maxClips: 3, maxMb: 64)
        }

        XCTAssertEqual(store.stats().totalRecordings, 3)
        XCTAssertEqual(store.list(filter: .ACTIONS_EXECUTED).count, 1)
        XCTAssertEqual(store.list(filter: .IDENTIFIED_SPEAKERS).first?.speakerName, "Nick")
        XCTAssertEqual(store.list(query: "Smart TVs").count, 1)
    }

    func testHttpProtocolParserAndBasicAuth() {
        let raw = Data("POST /api/ask?room=Office HTTP/1.1\r\nHost: 127.0.0.1:8090\r\nAuthorization: Basic YWRtaW46c2VjcmV0\r\nContent-Length: 16\r\n\r\n{\"query\":\"test\"}".utf8)
        XCTAssertEqual(HttpProtocolHelper.expectedTotalBytesIfComplete(raw), raw.count)
        let parsed = HttpProtocolHelper.parseRequest(raw)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.method, "POST")
        XCTAssertEqual(parsed?.path, "/api/ask")
        XCTAssertEqual(parsed?.queryParams["room"], "Office")
        XCTAssertTrue(HttpProtocolHelper.checkBasicAuth(headers: parsed!.headers, username: "admin", password: "secret"))
        XCTAssertFalse(HttpProtocolHelper.checkBasicAuth(headers: parsed!.headers, username: "admin", password: "wrong"))
    }
}
