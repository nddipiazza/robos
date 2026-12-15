import Foundation
import RobOSAssistantCore

#if canImport(Darwin)
import Darwin
#endif
#if canImport(Security)
import Security
#endif
#if canImport(AVFoundation)
import AVFoundation
#endif
#if canImport(Speech)
import Speech
#endif
#if canImport(Network)
import Network
#endif
#if os(iOS)
import UIKit
#endif

// MARK: - Keychain Encrypted Basic Auth Password Vault

public final class KeychainAuthVault: AuthVault, @unchecked Sendable {
    private let service = "com.robos.ipad.assistant.basicauth"
    private let account = "lan-console-password"
    private let fallback = MemoryAuthVault()

    public init() {}

    public func getPassword() -> String {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data, let str = String(data: data, encoding: .utf8) {
            return str
        }
        return fallback.getPassword()
        #else
        return fallback.getPassword()
        #endif
    }

    public func setPassword(_ password: String) {
        fallback.setPassword(password)
        #if canImport(Security)
        let delQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(delQuery as CFDictionary)
        guard !password.isEmpty, let data = password.data(using: .utf8) else { return }
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
        ]
        _ = SecItemAdd(addQuery as CFDictionary, nil)
        #endif
    }
}

// MARK: - Device Wi-Fi IP & Power Telemetry

public enum DeviceTelemetryInspector {
    public static func currentWifiIPv4() -> String {
        #if canImport(Darwin)
        var address = ""
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return "" }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let cur = ptr {
            let interface = cur.pointee
            if let sa = interface.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" || name.hasPrefix("en") {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(
                        sa,
                        socklen_t(sa.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    ) == 0 {
                        let candidate = String(cString: hostname)
                        if !candidate.hasPrefix("127.") && !candidate.hasPrefix("169.254.") {
                            address = candidate
                            if name == "en0" { break }
                        }
                    }
                }
            }
            ptr = interface.ifa_next
        }
        return address
        #else
        return ""
        #endif
    }

    @MainActor
    public static func currentBatteryInfo() -> (percent: Int, charging: Bool) {
        #if os(iOS)
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = UIDevice.current.batteryLevel
        let pct = level >= 0 ? Int((level * 100).rounded()) : -1
        let state = UIDevice.current.batteryState
        let charging = (state == .charging || state == .full)
        return (pct, charging)
        #else
        return (-1, false)
        #endif
    }

    @MainActor
    public static func setKeepScreenAwake(_ awake: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = awake
        #endif
    }

    @MainActor
    public static func copyToClipboard(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #endif
    }
}

// MARK: - Audio Playback (Clips, TTS Replies & Wake-Ack Chime)

#if canImport(AVFoundation)
public final class AppleSpeakerPlayer: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var onFinished: (() -> Void)?

    public var isPlaying: Bool {
        player?.isPlaying == true
    }

    public func playWavData(_ data: Data, completion: (() -> Void)? = nil) {
        stop()
        do {
            let p = try AVAudioPlayer(data: data)
            p.delegate = self
            p.prepareToPlay()
            self.onFinished = completion
            self.player = p
            p.play()
        } catch {
            completion?()
        }
    }

    public func stop() {
        player?.stop()
        player = nil
        let cb = onFinished
        onFinished = nil
        cb?()
    }

    public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        self.player = nil
        let cb = onFinished
        onFinished = nil
        cb?()
    }
}
#else
public final class AppleSpeakerPlayer {
    public var isPlaying: Bool { false }
    public init() {}
    public func playWavData(_ data: Data, completion: (() -> Void)? = nil) { completion?() }
    public func stop() {}
}
#endif

// MARK: - Continuous 24/7 Microphone + Live Speech Engine

#if canImport(AVFoundation) && canImport(Speech)
public final class AppleMicrophoneSpeechEngine: @unchecked Sendable {
    private let lock = NSLock()
    private let audioEngine = AVAudioEngine()
    private let speechRecognizer: SFSpeechRecognizer? =
        SFSpeechRecognizer(locale: Locale(identifier: "en-US")) ?? SFSpeechRecognizer()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var running = false
    private var latestTranscriptText: String = ""
    private var requestStartedAt = Date()
    private var taskGeneration: UInt64 = 0

    public var onPcm16Frame: ((Data) -> Void)?
    public var onPartialTranscript: ((String) -> Void)?
    public var onSttDiagnostic: ((String) -> Void)?

    public init() {}

    public var isSpeechReady: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized && (speechRecognizer?.isAvailable ?? false)
    }

    public var supportsOfflineOnDevice: Bool {
        speechRecognizer?.supportsOnDeviceRecognition ?? false
    }

    public static func hasMicPermission() -> Bool {
        #if os(iOS)
        return AVAudioApplication.shared.recordPermission == .granted
        #else
        return true
        #endif
    }

    public static func requestPermissions(completion: @escaping @Sendable (Bool, Bool) -> Void) {
        #if os(iOS)
        AVAudioApplication.requestRecordPermission { micGranted in
            SFSpeechRecognizer.requestAuthorization { sttStatus in
                DispatchQueue.main.async {
                    completion(micGranted, sttStatus == .authorized)
                }
            }
        }
        #else
        SFSpeechRecognizer.requestAuthorization { sttStatus in
            DispatchQueue.main.async {
                completion(true, sttStatus == .authorized)
            }
        }
        #endif
    }

    public func start() throws {
        lock.lock()
        let alreadyRunning = running
        lock.unlock()
        guard !alreadyRunning else { return }

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        // Use .default mode (never .measurement, which disables iPad MEMS mic pre-amp & beamforming!)
        try session.setCategory(
            .playAndRecord,
            mode: .default,
            options: [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP, .mixWithOthers]
        )
        try? session.setPreferredSampleRate(48000)
        try? session.setPreferredIOBufferDuration(0.02)
        try session.setActive(true, options: [])
        if session.isInputGainSettable {
            try? session.setInputGain(1.0)
        }
        #endif

        let inputNode = audioEngine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0, hwFormat.channelCount > 0 else {
            throw NSError(domain: "RobOSAssistant", code: -1, userInfo: [NSLocalizedDescriptionKey: "Microphone input format unavailable"])
        }

        inputNode.removeTap(onBus: 0)
        lock.lock()
        running = true
        startRecognitionTaskLocked()
        lock.unlock()

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            guard let self = self else { return }
            self.lock.lock()
            let req = self.recognitionRequest
            self.lock.unlock()
            req?.append(buffer)

            let pcm16 = Self.downsampleTo16kHzPcm16Le(buffer: buffer)
            if !pcm16.isEmpty {
                self.onPcm16Frame?(pcm16)
            }
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            lock.lock()
            running = false
            teardownRecognitionTaskLocked()
            lock.unlock()
            inputNode.removeTap(onBus: 0)
            throw error
        }
    }

    public func stop() {
        lock.lock()
        let wasRunning = running
        running = false
        teardownRecognitionTaskLocked()
        lock.unlock()
        guard wasRunning else { return }
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.stop()
    }

    public func consumeAndRotateTranscript() -> String {
        lock.lock()
        let captured = latestTranscriptText.trimmingCharacters(in: .whitespacesAndNewlines)
        latestTranscriptText = ""
        if running {
            teardownRecognitionTaskLocked()
            startRecognitionTaskLocked()
        }
        lock.unlock()
        return captured
    }

    public func rotateIfStaleWhenIdle() {
        lock.lock()
        defer { lock.unlock() }
        guard running else { return }
        if Date().timeIntervalSince(requestStartedAt) > 48 && latestTranscriptText.isEmpty {
            teardownRecognitionTaskLocked()
            startRecognitionTaskLocked()
        }
    }

    private func scheduleRestartRecognitionTask(expectedGen: UInt64, afterSeconds: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + afterSeconds) { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            defer { self.lock.unlock() }
            guard self.running, self.taskGeneration == expectedGen else { return }
            self.teardownRecognitionTaskLocked()
            self.startRecognitionTaskLocked()
        }
    }

    private func startRecognitionTaskLocked() {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            return
        }
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            onSttDiagnostic?("Apple Speech engine unavailable — verify Dictation is enabled in iPad Settings → General → Keyboard.")
            return
        }

        taskGeneration &+= 1
        let gen = taskGeneration

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        // Do NOT force requiresOnDeviceRecognition = true; Apple Speech automatically uses on-device
        // neural models when cached and seamlessly avoids kAFAssistantErrorDomain 1101/203 when the
        // offline MobileAsset has not finished downloading yet.
        req.requiresOnDeviceRecognition = false
        if #available(iOS 16.0, macOS 13.0, *) {
            req.addsPunctuation = true
        }

        self.recognitionRequest = req
        self.requestStartedAt = Date()

        self.recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self = self else { return }
            self.lock.lock()
            let stillCurrent = self.running && (self.taskGeneration == gen)
            self.lock.unlock()
            guard stillCurrent else { return }

            if let res = result {
                let text = res.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    self.lock.lock()
                    if self.taskGeneration == gen {
                        self.latestTranscriptText = text
                    }
                    self.lock.unlock()
                    self.onPartialTranscript?(text)
                }
                if res.isFinal {
                    self.scheduleRestartRecognitionTask(expectedGen: gen, afterSeconds: 0.15)
                    return
                }
            }

            if let err = error {
                self.onSttDiagnostic?(err.localizedDescription)
                self.scheduleRestartRecognitionTask(expectedGen: gen, afterSeconds: 0.9)
            }
        }
    }

    private func teardownRecognitionTaskLocked() {
        taskGeneration &+= 1
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
    }

    private static func softClipSample(_ x: Float) -> Float {
        if abs(x) <= 0.80 { return x }
        return Float(tanh(Double(x)))
    }

    private static func downsampleTo16kHzPcm16Le(buffer: AVAudioPCMBuffer, preGain: Float = 2.4) -> Data {
        let frameCount = Int(buffer.frameLength)
        let srcRate = buffer.format.sampleRate
        guard frameCount > 0, srcRate > 0 else { return Data() }

        let targetRate = 16000.0
        let ratio = srcRate / targetRate
        let outSamples = max(1, Int(Double(frameCount) / ratio))
        var out = Data(capacity: outSamples * 2)

        if let floatChannels = buffer.floatChannelData {
            let src = floatChannels[0]
            for i in 0..<outSamples {
                let srcPos = Double(i) * ratio
                let idx0 = min(frameCount - 1, Int(srcPos))
                let idx1 = min(frameCount - 1, idx0 + 1)
                let frac = Float(srcPos - Double(idx0))
                let raw = src[idx0] * (1.0 - frac) + src[idx1] * frac
                let boosted = softClipSample(raw * preGain)
                let clamped = max(-1.0, min(1.0, boosted))
                let s16 = Int16(clamped * 32767.0)
                var le = s16.littleEndian
                Swift.withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
            }
            return out
        }

        if let int16Channels = buffer.int16ChannelData {
            let src = int16Channels[0]
            for i in 0..<outSamples {
                let srcPos = Double(i) * ratio
                let idx0 = min(frameCount - 1, Int(srcPos))
                let idx1 = min(frameCount - 1, idx0 + 1)
                let frac = Float(srcPos - Double(idx0))
                let raw = (Float(src[idx0]) * (1.0 - frac) + Float(src[idx1]) * frac) / 32768.0
                let boosted = softClipSample(raw * preGain)
                let clamped = max(-1.0, min(1.0, boosted))
                let s16 = Int16(clamped * 32767.0)
                var le = s16.littleEndian
                Swift.withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
            }
            return out
        }

        return Data()
    }
}
#endif

// MARK: - Embedded LAN HTTP Surveillance Server (:8090)

#if canImport(Network)
public protocol LanServerBridge: AnyObject {
    func snapshotConfig() -> AssistantConfig
    func snapshotStatus() -> AssistantRuntimeStatus
    func handleRemoteConnect(host: String, port: Int) -> AssistantRuntimeStatus
    func handleRemoteDisconnect() -> AssistantRuntimeStatus
    func handleRemoteAsk(query: String, completion: @escaping @Sendable (Result<AudioRecordingEntry, Error>) -> Void)
    func handleRemoteSpeak(wavBytes: Data, caption: String)
    func handleRemoteEnroll(recordingId: String, speakerName: String, completion: @escaping @Sendable (Result<AudioRecordingEntry, Error>) -> Void)
}

public final class LanHttpAssistantServer: @unchecked Sendable {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.robos.ipad.assistant.http", qos: .userInitiated)
    private let archiveStore: RecordingArchiveStore
    private let liveHub: LiveAudioHub
    private let authVault: AuthVault
    private weak var bridge: LanServerBridge?
    public private(set) var boundPort: Int = 8090

    public init(
        archiveStore: RecordingArchiveStore,
        liveHub: LiveAudioHub,
        authVault: AuthVault,
        bridge: LanServerBridge
    ) {
        self.archiveStore = archiveStore
        self.liveHub = liveHub
        self.authVault = authVault
        self.bridge = bridge
    }

    public func start(port: Int) {
        stop()
        let safePort = UInt16(min(65535, max(1024, port)))
        guard let nwPort = NWEndpoint.Port(rawValue: safePort) else { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        guard let lst = try? NWListener(using: params, on: nwPort) else { return }
        self.boundPort = Int(safePort)
        lst.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
        }
        lst.start(queue: queue)
        self.listener = lst
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        receiveFullHttpRequest(conn: conn, accumulated: Data())
    }

    private func receiveFullHttpRequest(conn: NWConnection, accumulated: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] content, _, isComplete, error in
            guard let self = self else {
                conn.cancel()
                return
            }
            var buffer = accumulated
            if let chunk = content, !chunk.isEmpty {
                buffer.append(chunk)
            }
            if let total = HttpProtocolHelper.expectedTotalBytesIfComplete(buffer) {
                if let req = HttpProtocolHelper.parseRequest(buffer.prefix(total)) {
                    self.routeRequest(req, on: conn)
                } else {
                    conn.cancel()
                }
                return
            }
            if isComplete || error != nil || buffer.count > 4 * 1024 * 1024 {
                conn.cancel()
                return
            }
            self.receiveFullHttpRequest(conn: conn, accumulated: buffer)
        }
    }

    private func sendAndClose(_ conn: NWConnection, response: Data) {
        conn.send(content: response, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func sendJson(_ conn: NWConnection, status: String = "200 OK", object: Any) {
        let body = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        sendAndClose(conn, response: HttpProtocolHelper.buildHttpResponse(status: status, body: body))
    }

    private func routeRequest(_ req: ParsedHttpRequest, on conn: NWConnection) {
        guard let bridge = self.bridge else {
            conn.cancel()
            return
        }
        let cfg = bridge.snapshotConfig()
        if cfg.authEnabled && !HttpProtocolHelper.checkBasicAuth(headers: req.headers, username: cfg.username, password: authVault.getPassword()) {
            let body = Data("{\"ok\":false,\"error\":\"Authentication required\"}".utf8)
            let resp = HttpProtocolHelper.buildHttpResponse(
                status: "401 Unauthorized",
                body: body,
                extraHeaders: ["WWW-Authenticate": "Basic realm=\"RobOS Assistant\""]
            )
            sendAndClose(conn, response: resp)
            return
        }

        if req.method == "OPTIONS" {
            sendAndClose(conn, response: HttpProtocolHelper.buildHttpResponse(status: "204 No Content", contentType: "text/plain"))
            return
        }

        if req.path == "/" && req.method == "GET" {
            let html = HttpProtocolHelper.buildWebConsoleHtml(config: cfg, status: bridge.snapshotStatus())
            sendAndClose(conn, response: HttpProtocolHelper.buildHttpResponse(contentType: "text/html; charset=utf-8", body: Data(html.utf8)))
            return
        }

        if req.path == "/api/status" && req.method == "GET" {
            let st = bridge.snapshotStatus()
            let dict: [String: Any] = [
                "ok": true,
                "service": "robos-assistant-ios",
                "deviceUuid": cfg.deviceUuid,
                "assistantName": cfg.assistantName,
                "room": cfg.room,
                "running": st.running,
                "listeningState": st.listeningState.rawValue,
                "listeningLabel": st.listeningState.label,
                "serverState": st.serverState.rawValue,
                "serverLabel": st.serverState.label,
                "actionsArmed": st.actionsArmed,
                "serverHost": st.serverHost,
                "serverPort": st.serverPort,
                "serverHostname": st.serverHostname,
                "serverLatencyMs": st.serverLatencyMs,
                "offlineSttState": st.offlineSttState.rawValue,
                "offlineSttLabel": st.offlineSttState.label,
                "rmsDbFs": st.rmsDbFs,
                "peakDbFs": st.peakDbFs,
                "vadSpeechActive": st.vadSpeechActive,
                "livePartialTranscript": st.livePartialTranscript,
                "totalRecordings": st.totalRecordings,
                "totalStorageBytes": st.totalStorageBytes,
                "actionsExecutedCount": st.actionsExecutedCount,
                "offlineRecordedCommandsCount": st.offlineRecordedCommandsCount,
                "batteryPercent": st.batteryPercent,
                "charging": st.charging,
                "enrolledSpeakers": st.enrolledSpeakers,
                "robosPeople": st.robosPeople,
            ]
            sendJson(conn, object: dict)
            return
        }

        if req.path == "/api/recordings" && req.method == "GET" {
            let q = req.queryParams["q"] ?? ""
            let fRaw = (req.queryParams["filter"] ?? "ALL").uppercased()
            let filter = RecordingFilter(rawValue: fRaw) ?? .ALL
            let limit = Int(req.queryParams["limit"] ?? "200") ?? 200
            let items = archiveStore.list(query: q, filter: filter, limit: limit)
            let stats = archiveStore.stats()
            let itemsData = (try? JSONEncoder().encode(items)) ?? Data("[]".utf8)
            let itemsJson = String(data: itemsData, encoding: .utf8) ?? "[]"
            let payload = "{\"ok\":true,\"count\":\(items.count),\"totalRecordings\":\(stats.totalRecordings),\"totalBytes\":\(stats.totalBytes),\"recordings\":\(itemsJson)}"
            sendAndClose(conn, response: HttpProtocolHelper.buildHttpResponse(body: Data(payload.utf8)))
            return
        }

        if req.path == "/api/recordings" && req.method == "DELETE" {
            archiveStore.clearAll()
            sendJson(conn, object: ["ok": true, "cleared": true])
            return
        }

        if req.path.hasPrefix("/recordings/") && req.path.hasSuffix(".wav") && req.method == "GET" {
            let fileId = String(req.path.dropFirst("/recordings/".count))
            guard let url = archiveStore.getWavURL(idOrFileName: fileId),
                  let wavData = try? Data(contentsOf: url) else {
                sendJson(conn, status: "404 Not Found", object: ["ok": false, "error": "Recording WAV not found"])
                return
            }
            sendAndClose(conn, response: HttpProtocolHelper.buildHttpResponse(contentType: "audio/wav", body: wavData))
            return
        }

        if req.path == "/audio.wav" && req.method == "GET" {
            let head = "HTTP/1.1 200 OK\r\nContent-Type: audio/wav\r\nCache-Control: no-cache\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n"
            var initPayload = Data(head.utf8)
            initPayload.append(WavCodec.buildStreamingWavHeader(sampleRate: cfg.sampleRate))
            conn.send(content: initPayload, completion: .contentProcessed { [weak self] err in
                guard let self = self, err == nil else {
                    conn.cancel()
                    return
                }
                var subId: UUID?
                subId = self.liveHub.addPcmListener { pcmChunk in
                    guard conn.state == .ready else { return false }
                    conn.send(content: pcmChunk, completion: .contentProcessed { sendErr in
                        if sendErr != nil, let id = subId {
                            self.liveHub.removePcmListener(id)
                            conn.cancel()
                        }
                    })
                    return true
                }
            })
            return
        }

        if req.path == "/api/stream" && req.method == "GET" {
            let head = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nAccess-Control-Allow-Origin: *\r\nConnection: keep-alive\r\n\r\n: connected\n\n"
            conn.send(content: Data(head.utf8), completion: .contentProcessed { [weak self] err in
                guard let self = self, err == nil else {
                    conn.cancel()
                    return
                }
                var subId: UUID?
                subId = self.liveHub.addSseListener { jsonLine in
                    guard conn.state == .ready else { return false }
                    let frame = Data("data: \(jsonLine)\n\n".utf8)
                    conn.send(content: frame, completion: .contentProcessed { sendErr in
                        if sendErr != nil, let id = subId {
                            self.liveHub.removeSseListener(id)
                            conn.cancel()
                        }
                    })
                    return true
                }
            })
            return
        }

        if req.path == "/api/ask" && req.method == "POST" {
            let jsonObj = (try? JSONSerialization.jsonObject(with: req.body)) as? [String: Any]
            let q = ((jsonObj?["query"] as? String) ?? (jsonObj?["text"] as? String) ?? (jsonObj?["message"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else {
                sendJson(conn, status: "400 Bad Request", object: ["ok": false, "error": "query is required"])
                return
            }
            bridge.handleRemoteAsk(query: q) { [weak self] result in
                switch result {
                case .success(let entry):
                    let entryData = (try? JSONEncoder().encode(entry)) ?? Data("{}".utf8)
                    let entryStr = String(data: entryData, encoding: .utf8) ?? "{}"
                    self?.sendAndClose(conn, response: HttpProtocolHelper.buildHttpResponse(body: Data("{\"ok\":true,\"recording\":\(entryStr)}".utf8)))
                case .failure(let err):
                    self?.sendJson(conn, status: "409 Conflict", object: ["ok": false, "error": err.localizedDescription])
                }
            }
            return
        }

        if req.path == "/api/speak" && req.method == "POST" {
            let jsonObj = (try? JSONSerialization.jsonObject(with: req.body)) as? [String: Any]
            if let b64 = jsonObj?["audioWavBase64"] as? String, let wav = Data(base64Encoded: b64) {
                bridge.handleRemoteSpeak(wavBytes: wav, caption: (jsonObj?["text"] as? String) ?? "")
                sendJson(conn, object: ["ok": true])
            } else {
                sendJson(conn, status: "400 Bad Request", object: ["ok": false, "error": "audioWavBase64 is required"])
            }
            return
        }

        if req.path == "/api/server/connect" && req.method == "POST" {
            let jsonObj = (try? JSONSerialization.jsonObject(with: req.body)) as? [String: Any]
            let host = (jsonObj?["host"] as? String) ?? ""
            let port = (jsonObj?["port"] as? Int) ?? 19188
            let st = bridge.handleRemoteConnect(host: host, port: port)
            sendJson(conn, object: ["ok": st.actionsArmed, "serverState": st.serverState.rawValue, "serverHost": st.serverHost])
            return
        }

        if req.path == "/api/server/disconnect" && req.method == "POST" {
            let st = bridge.handleRemoteDisconnect()
            sendJson(conn, object: ["ok": true, "serverState": st.serverState.rawValue])
            return
        }

        sendJson(conn, status: "404 Not Found", object: ["ok": false, "error": "Not found: \(req.path)"])
    }
}
#endif
