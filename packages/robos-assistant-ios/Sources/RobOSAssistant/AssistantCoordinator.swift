import Foundation
import RobOSAssistantCore

#if canImport(SwiftUI)
import SwiftUI
#endif

#if canImport(SwiftUI)
private final class CoordinatorSnapshotBox: @unchecked Sendable {
    private let lock = NSLock()
    private var cfg: AssistantConfig
    private var st: AssistantRuntimeStatus
    private var echoCooldown: Date = .distantPast

    init(config: AssistantConfig, status: AssistantRuntimeStatus) {
        self.cfg = config
        self.st = status
    }

    func update(config: AssistantConfig, status: AssistantRuntimeStatus) {
        lock.lock()
        self.cfg = config
        self.st = status
        lock.unlock()
    }

    func getConfig() -> AssistantConfig {
        lock.lock()
        defer { lock.unlock() }
        return cfg
    }

    func getStatus() -> AssistantRuntimeStatus {
        lock.lock()
        defer { lock.unlock() }
        return st
    }

    func getEchoCooldownUntil() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return echoCooldown
    }

    func setEchoCooldownUntil(_ date: Date) {
        lock.lock()
        self.echoCooldown = date
        lock.unlock()
    }
}

@MainActor
public final class AssistantCoordinator: ObservableObject {
    @Published public var config: AssistantConfig
    @Published public var status: AssistantRuntimeStatus
    @Published public var recordings: [AudioRecordingEntry] = []
    @Published public var searchQuery: String = ""
    @Published public var selectedFilter: RecordingFilter = .ALL
    @Published public var oledBlackoutActive: Bool = false

    private let configStore: FileConfigStore
    nonisolated public let authVault: KeychainAuthVault
    nonisolated public let archiveStore: RecordingArchiveStore
    nonisolated public let liveHub = LiveAudioHub()
    nonisolated private let serverClient = RobosVoiceServerClient()
    private let speakerPlayer = AppleSpeakerPlayer()
    nonisolated private let vadSegmenter: AdaptiveVadSegmenter
    nonisolated private let snapshotBox: CoordinatorSnapshotBox

    #if canImport(AVFoundation) && canImport(Speech)
    private let micSpeechEngine = AppleMicrophoneSpeechEngine()
    #endif
    #if canImport(Network)
    private var lanServer: LanHttpAssistantServer?
    #endif

    private var startedAt = Date()
    private var heartbeatTimer: Timer?
    private var wakeFinalizeTask: Task<Void, Never>?

    public init(defaultHostIp: String = "") {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        self.configStore = FileConfigStore(fileURL: docs.appendingPathComponent("assistant-config.json"))
        self.authVault = KeychainAuthVault()
        self.archiveStore = RecordingArchiveStore(rootDir: docs.appendingPathComponent("recordings", isDirectory: true))

        var loaded = configStore.load(defaultModelName: "RobOS Voice Assistant")
        if loaded.robosServerHost.isEmpty && !defaultHostIp.isEmpty {
            loaded.robosServerHost = defaultHostIp
            loaded = configStore.save(loaded)
        }
        self.config = loaded

        var initStatus = AssistantRuntimeStatus()
        initStatus.port = loaded.port
        initStatus.serverHost = loaded.robosServerHost
        initStatus.serverPort = loaded.robosServerPort
        initStatus.serverState = loaded.robosServerEnabled ? .OFFLINE_RECORDER_ONLY : .DISABLED_RECORDER_ONLY
        initStatus.wifiIp = DeviceTelemetryInspector.currentWifiIPv4()
        initStatus.wifiConnected = !initStatus.wifiIp.isEmpty
        let batt = DeviceTelemetryInspector.currentBatteryInfo()
        initStatus.batteryPercent = batt.percent
        initStatus.charging = batt.charging
        self.status = initStatus

        self.snapshotBox = CoordinatorSnapshotBox(config: loaded, status: initStatus)
        self.vadSegmenter = AdaptiveVadSegmenter(
            sampleRate: loaded.sampleRate,
            sensitivity: loaded.vadSensitivity,
            silenceHangMs: loaded.silenceHangMs,
            preRollMs: loaded.preRollMs,
            maxClipSeconds: loaded.maxClipSeconds
        )

        refreshArchive()
        setupCallbacks()
        startLanServer()
        startHeartbeat()

        DeviceTelemetryInspector.setKeepScreenAwake(loaded.keepScreenAwake)

        if loaded.enabled {
            requestPermissionsAndStart()
        }
        if loaded.robosServerEnabled {
            if !loaded.robosServerHost.isEmpty {
                connectToServer(host: loaded.robosServerHost, port: loaded.robosServerPort)
            } else {
                discoverServerOnWifi()
            }
        }
    }

    private func syncSnapshots() {
        snapshotBox.update(config: config, status: status)
    }

    public var hasBasicAuthPassword: Bool {
        !authVault.getPassword().isEmpty
    }

    public var filteredRecordings: [AudioRecordingEntry] {
        archiveStore.list(query: searchQuery, filter: selectedFilter, limit: 300)
    }

    public func refreshArchive() {
        let stats = archiveStore.stats()
        recordings = archiveStore.list(query: searchQuery, filter: selectedFilter, limit: 300)
        status.totalRecordings = stats.totalRecordings
        status.totalStorageBytes = stats.totalBytes
        status.actionsExecutedCount = stats.actionsExecutedCount
        status.offlineRecordedCommandsCount = stats.offlineRecordedCommandsCount
        syncSnapshots()
    }

    private func setupCallbacks() {
        #if canImport(AVFoundation) && canImport(Speech)
        micSpeechEngine.onPartialTranscript = { [weak self] text in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if Date() < self.snapshotBox.getEchoCooldownUntil() { return }
                self.status.livePartialTranscript = text
                self.status.offlineSttState = .READY
                self.syncSnapshots()

                // Fast wake-word finalizer: if the user spoke an actionable "Commander, <command>"
                // and stopped speaking for 1.15s, flush the active utterance immediately even if
                // background room audio (TV / fan) would otherwise keep raw RMS above threshold.
                self.wakeFinalizeTask?.cancel()
                if self.config.wakeWordEnabled {
                    let wake = WakeWordParser.parse(text)
                    if wake.matched && !wake.isGreetingOnly {
                        let hangNs = UInt64(max(800, min(2200, self.config.silenceHangMs))) * 1_000_000
                        self.wakeFinalizeTask = Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: hangNs)
                            guard !Task.isCancelled, let self = self else { return }
                            if let flushed = self.vadSegmenter.flushActiveUtterance() {
                                self.handleCapturedUtterance(flushed)
                            }
                        }
                    }
                }
            }
        }

        micSpeechEngine.onSttDiagnostic = { [weak self] detail in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.status.offlineSttStatusDetail = detail
                self.syncSnapshots()
            }
        }

        micSpeechEngine.onPcm16Frame = { [weak self] pcm16 in
            guard let self = self else { return }
            self.liveHub.publishPcm(pcm16)
            if Date() < self.snapshotBox.getEchoCooldownUntil() { return }

            let telemetry = self.vadSegmenter.processPcm16Le(pcm16) { utterance in
                Task { @MainActor [weak self] in
                    self?.handleCapturedUtterance(utterance)
                }
            }

            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.status.rmsDbFs = telemetry.rmsDbFs
                self.status.peakDbFs = telemetry.peakDbFs
                self.status.noiseFloorDbFs = telemetry.noiseFloorDbFs
                self.status.vadSpeechActive = telemetry.speechActive
                self.status.waveformBars = telemetry.bars
                if self.status.running && !self.speakerPlayer.isPlaying && self.status.listeningState != .PROCESSING_ACTION {
                    self.status.listeningState = telemetry.inUtterance ? .RECORDING_SPEECH : .LISTENING
                }
                if !telemetry.inUtterance {
                    self.micSpeechEngine.rotateIfStaleWhenIdle()
                }
                self.syncSnapshots()
            }
        }
        #endif
    }

    private func startLanServer() {
        #if canImport(Network)
        let srv = LanHttpAssistantServer(
            archiveStore: archiveStore,
            liveHub: liveHub,
            authVault: authVault,
            bridge: self
        )
        srv.start(port: config.port)
        self.lanServer = srv
        #endif
    }

    private func startHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.status.wifiIp = DeviceTelemetryInspector.currentWifiIPv4()
                self.status.wifiConnected = !self.status.wifiIp.isEmpty
                let batt = DeviceTelemetryInspector.currentBatteryInfo()
                self.status.batteryPercent = batt.percent
                self.status.charging = batt.charging
                self.status.uptimeSeconds = Int64(Date().timeIntervalSince(self.startedAt))
                self.status.activeListeners = self.liveHub.activeAudioListeners
                self.syncSnapshots()

                if self.config.robosServerEnabled {
                    if self.config.robosServerHost.isEmpty {
                        if self.status.serverState != .CONNECTED && self.status.serverState != .DISCOVERING && self.status.wifiConnected {
                            self.discoverServerOnWifi()
                        }
                    } else {
                        let host = self.config.robosServerHost
                        let port = self.config.robosServerPort
                        let cfg = self.config
                        DispatchQueue.global(qos: .utility).async { [weak self] in
                            guard let self = self else { return }
                            let probe = self.serverClient.probeServer(
                                hostIp: host,
                                port: port,
                                timeoutMs: 900,
                                deviceUuid: cfg.deviceUuid,
                                assistantName: cfg.assistantName,
                                room: cfg.room,
                                phonePort: cfg.port
                            )
                            Task { @MainActor [weak self] in
                                guard let self = self else { return }
                                if probe.reachable {
                                    let becameConnected = (self.status.serverState != .CONNECTED)
                                    self.status.serverState = .CONNECTED
                                    self.status.serverHost = probe.hostIp
                                    self.status.serverHostname = probe.hostname
                                    self.status.serverTtsEngine = probe.ttsEngine
                                    self.status.serverLatencyMs = probe.latencyMs
                                    self.syncSnapshots()
                                    if becameConnected {
                                        self.refreshSpeakersInBackground(host: probe.hostIp, port: port)
                                    }
                                } else if self.status.serverState != .DISCOVERING && self.status.wifiConnected {
                                    // Configured IP unreachable -> automatically scan Wi-Fi subnet to self-heal (e.g. find .25)
                                    self.discoverServerOnWifi()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    public func requestPermissionsAndStart() {
        #if canImport(AVFoundation) && canImport(Speech)
        status.listeningState = .STARTING
        AppleMicrophoneSpeechEngine.requestPermissions { [weak self] micGranted, sttGranted in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.status.offlineSttState = sttGranted ? .READY : .NOT_INSTALLED
                self.status.offlineSttProgressPct = sttGranted ? 100 : 0
                self.status.offlineSttStatusDetail = sttGranted
                    ? (self.micSpeechEngine.supportsOfflineOnDevice ? "Apple Neural Engine + Speech STT Active" : "Apple Speech Engine Active")
                    : "Grant Speech Recognition permission in Settings for live dictation"
                guard micGranted else {
                    self.status.running = false
                    self.status.listeningState = .PERMISSION_NEEDED
                    self.status.errorMessage = "Grant Microphone permission in iPad Settings to start 24/7 listening."
                    self.syncSnapshots()
                    return
                }
                self.startListening()
            }
        }
        #endif
    }

    public func startListening() {
        #if canImport(AVFoundation) && canImport(Speech)
        do {
            vadSegmenter.reset()
            try micSpeechEngine.start()
            status.running = true
            status.errorMessage = ""
            status.listeningState = .LISTENING
            status.offlineSttState = micSpeechEngine.isSpeechReady ? .READY : .NOT_INSTALLED
            syncSnapshots()
        } catch {
            status.running = false
            status.listeningState = .ERROR
            status.errorMessage = error.localizedDescription
            syncSnapshots()
        }
        #endif
    }

    public func stopListening() {
        #if canImport(AVFoundation) && canImport(Speech)
        micSpeechEngine.stop()
        #endif
        status.running = false
        status.listeningState = .PAUSED
        status.vadSpeechActive = false
        status.livePartialTranscript = ""
        syncSnapshots()
    }

    public func updateConfig(_ mutate: (inout AssistantConfig) -> Void) {
        let oldPort = config.port
        var draft = config
        mutate(&draft)
        config = configStore.save(draft)

        vadSegmenter.updateTuning(
            sensitivity: config.vadSensitivity,
            silenceHangMs: config.silenceHangMs,
            maxClipSeconds: config.maxClipSeconds
        )
        archiveStore.enforceRetention(maxClips: config.retentionMaxClips, maxMb: config.retentionMaxMb)
        DeviceTelemetryInspector.setKeepScreenAwake(config.keepScreenAwake || oledBlackoutActive)

        status.port = config.port
        status.serverHost = config.robosServerHost
        status.serverPort = config.robosServerPort
        if !config.robosServerEnabled {
            status.serverState = .DISABLED_RECORDER_ONLY
        } else if status.serverState == .DISABLED_RECORDER_ONLY {
            status.serverState = .OFFLINE_RECORDER_ONLY
        }

        if config.port != oldPort {
            startLanServer()
        }
        if config.enabled && !status.running {
            requestPermissionsAndStart()
        } else if !config.enabled && status.running {
            stopListening()
        }
        refreshArchive()
    }

    private func refreshSpeakersInBackground(host: String, port: Int) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            let sp = self.serverClient.fetchSpeakersInfo(hostIp: host, port: port)
            guard sp.ok else { return }
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.status.enrolledSpeakers = sp.enrolledNames
                self.status.robosPeople = sp.robosPeopleNames
                self.syncSnapshots()
            }
        }
    }

    public func connectToServer(host: String, port: Int, autoDiscoverFallback: Bool = true) {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty else {
            discoverServerOnWifi()
            return
        }
        updateConfig {
            $0.robosServerEnabled = true
            $0.robosServerHost = cleanHost
            $0.robosServerPort = port
        }
        status.serverState = .DISCOVERING
        syncSnapshots()

        let cfg = config
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let probe = self.serverClient.probeServer(
                hostIp: cleanHost,
                port: port,
                timeoutMs: 1200,
                deviceUuid: cfg.deviceUuid,
                assistantName: cfg.assistantName,
                room: cfg.room,
                phonePort: cfg.port
            )
            let speakers = probe.reachable ? self.serverClient.fetchSpeakersInfo(hostIp: cleanHost, port: port) : nil
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if probe.reachable {
                    self.status.serverState = .CONNECTED
                    self.status.serverHost = probe.hostIp
                    self.status.serverPort = probe.port
                    self.status.serverHostname = probe.hostname
                    self.status.serverTtsEngine = probe.ttsEngine
                    self.status.serverLatencyMs = probe.latencyMs
                    if let sp = speakers, sp.ok {
                        self.status.enrolledSpeakers = sp.enrolledNames
                        self.status.robosPeople = sp.robosPeopleNames
                    }
                    self.syncSnapshots()
                } else if autoDiscoverFallback {
                    self.discoverServerOnWifi()
                } else {
                    self.status.serverState = .OFFLINE_RECORDER_ONLY
                    self.syncSnapshots()
                }
            }
        }
    }

    public func discoverServerOnWifi() {
        let wifiIp = DeviceTelemetryInspector.currentWifiIPv4()
        status.wifiIp = wifiIp
        status.wifiConnected = !wifiIp.isEmpty
        status.serverState = .DISCOVERING
        syncSnapshots()

        let cfg = config
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let found = self.serverClient.discoverServerHostIp(
                wifiIp: wifiIp,
                port: cfg.robosServerPort,
                cachedHostIp: cfg.robosServerHost,
                deviceUuid: cfg.deviceUuid,
                assistantName: cfg.assistantName,
                room: cfg.room,
                phonePort: cfg.port
            )
            let speakers = (found?.reachable == true) ? self.serverClient.fetchSpeakersInfo(hostIp: found!.hostIp, port: found!.port) : nil
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if let winner = found, winner.reachable {
                    self.updateConfig {
                        $0.robosServerEnabled = true
                        $0.robosServerHost = winner.hostIp
                        $0.robosServerPort = winner.port
                    }
                    self.status.serverState = .CONNECTED
                    self.status.serverHost = winner.hostIp
                    self.status.serverHostname = winner.hostname
                    self.status.serverTtsEngine = winner.ttsEngine
                    self.status.serverLatencyMs = winner.latencyMs
                    if let sp = speakers, sp.ok {
                        self.status.enrolledSpeakers = sp.enrolledNames
                        self.status.robosPeople = sp.robosPeopleNames
                    }
                } else {
                    self.status.serverState = .OFFLINE_RECORDER_ONLY
                }
                self.syncSnapshots()
            }
        }
    }

    private func handleCapturedUtterance(_ utterance: CapturedUtterance) {
        wakeFinalizeTask?.cancel()
        wakeFinalizeTask = nil
        #if canImport(AVFoundation) && canImport(Speech)
        let localTranscript = micSpeechEngine.consumeAndRotateTranscript()
        #else
        let localTranscript = ""
        #endif

        let wavBytes = WavCodec.encodePcm16Mono(pcm16le: utterance.pcm16le, sampleRate: utterance.sampleRate)
        let cfg = config
        let serverConnected = status.actionsArmed
        let serverHost = status.serverHost.isEmpty ? cfg.robosServerHost : status.serverHost
        let clipId = UUID().uuidString.lowercased()
        let iso = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(utterance.startedEpochMs) / 1000.0))

        if !serverConnected {
            status.livePartialTranscript = ""
            // Core Rule: Recorder Mode Only — save .wav + offline transcript locally, never run actions
            let wake = cfg.wakeWordEnabled ? WakeWordParser.parse(localTranscript) : WakeWordMatch(matched: false)
            if localTranscript.isEmpty && !cfg.saveNonSpeechNoise && utterance.durationMs < 450 {
                syncSnapshots()
                return
            }
            if !cfg.recordAllSpeech && !wake.matched {
                syncSnapshots()
                return
            }
            let outcome: ActionOutcomeStatus = (wake.matched && !wake.isGreetingOnly) ? .SERVER_OFFLINE_RECORDED_ONLY : .AMBIENT_RECORDED
            let entry = AudioRecordingEntry(
                id: clipId,
                createdAtIso: iso,
                epochMs: utterance.startedEpochMs,
                room: cfg.room,
                assistantName: cfg.assistantName,
                wavFileName: "\(clipId).wav",
                durationMs: utterance.durationMs,
                peakDbFs: utterance.peakDbFs,
                transcript: localTranscript.isEmpty ? "(speech clip recorded — offline)" : localTranscript,
                sttSource: "apple-speech-stt",
                wakeWordDetected: wake.matched,
                wakeTrigger: wake.trigger,
                commandQuery: wake.query,
                serverConnectedAtCapture: false,
                actionStatus: outcome
            )
            let saved = archiveStore.saveRecording(wavBytes: wavBytes, entryWithoutSize: entry, maxClips: cfg.retentionMaxClips, maxMb: cfg.retentionMaxMb)
            publishSseRecordingEvent(type: "recorded", entry: saved)
            refreshArchive()
            return
        }

        status.livePartialTranscript = localTranscript.isEmpty
            ? "Transcribing speech with RobOS Server Whisper…"
            : localTranscript
        syncSnapshots()

        // Connected to RobOS Voice Server (:19188) -> offload WAV for Server Whisper + Speaker ID + "Commander" skill execution
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let rawResult = self.serverClient.processUtteranceAudio(
                hostIp: serverHost,
                port: cfg.robosServerPort,
                config: cfg,
                wavBytes: wavBytes,
                fallbackTranscript: localTranscript,
                onWakeAck: { [weak self] trigger, query, _ in
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        self.playWakeAckChime()
                        self.status.listeningState = .PROCESSING_ACTION
                        self.status.livePartialTranscript = "🔔 Heard \(trigger) — working on: \"\(query)\""
                        self.syncSnapshots()
                    }
                }
            )

            var result = rawResult
            let candidateTranscript = !rawResult.transcript.isEmpty ? rawResult.transcript : localTranscript
            let localWake = cfg.wakeWordEnabled ? WakeWordParser.parse(candidateTranscript) : WakeWordMatch(matched: false)
            let hasEnrolledVoices = !self.snapshotBox.getStatus().enrolledSpeakers.isEmpty

            if rawResult.ok, !rawResult.wakeWordDetected, localWake.matched, !localWake.isGreetingOnly {
                if cfg.requireAuthorizedSpeaker && hasEnrolledVoices && rawResult.speakerId.isEmpty {
                    result = ServerAudioProcessResult(
                        ok: true,
                        isSpeech: true,
                        transcript: candidateTranscript,
                        sttSource: rawResult.sttSource,
                        wakeWordDetected: true,
                        greetingOnly: false,
                        actionExecuted: false,
                        unauthorizedSpeaker: true,
                        trigger: localWake.trigger,
                        query: localWake.query,
                        response: "",
                        skill: "",
                        actionDone: "Blocked — voiceprint did not match an authorized RobOS User",
                        speakerId: "",
                        speakerName: "",
                        speakerFullName: "",
                        speakerConfidencePct: 0,
                        audioWavBytes: nil,
                        error: ""
                    )
                } else {
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        self.playWakeAckChime()
                        self.status.listeningState = .PROCESSING_ACTION
                        self.status.livePartialTranscript = "🔔 Heard \(localWake.trigger) — working on: \"\(localWake.query)\""
                        self.syncSnapshots()
                    }
                    let turn = self.serverClient.executePhoneTurn(
                        hostIp: serverHost,
                        port: cfg.robosServerPort,
                        config: cfg,
                        trigger: localWake.trigger,
                        query: localWake.query,
                        fullTranscript: candidateTranscript
                    )
                    result = ServerAudioProcessResult(
                        ok: turn.ok,
                        isSpeech: true,
                        transcript: candidateTranscript,
                        sttSource: rawResult.sttSource,
                        wakeWordDetected: true,
                        greetingOnly: false,
                        actionExecuted: turn.ok,
                        unauthorizedSpeaker: false,
                        trigger: localWake.trigger,
                        query: localWake.query,
                        response: turn.response,
                        skill: turn.skill,
                        actionDone: turn.actionDone,
                        speakerId: rawResult.speakerId,
                        speakerName: rawResult.speakerName,
                        speakerFullName: rawResult.speakerFullName,
                        speakerConfidencePct: rawResult.speakerConfidencePct,
                        audioWavBytes: turn.audioWavBytes,
                        error: turn.error
                    )
                }
            }

            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let finalTranscript = !result.transcript.isEmpty ? result.transcript : localTranscript
                if finalTranscript.isEmpty && !cfg.saveNonSpeechNoise && !result.wakeWordDetected {
                    self.status.listeningState = self.status.running ? .LISTENING : .PAUSED
                    self.status.livePartialTranscript = ""
                    self.syncSnapshots()
                    return
                }
                if !cfg.recordAllSpeech && !result.wakeWordDetected {
                    self.status.listeningState = self.status.running ? .LISTENING : .PAUSED
                    self.status.livePartialTranscript = ""
                    self.syncSnapshots()
                    return
                }

                let outcome: ActionOutcomeStatus
                if !result.ok {
                    outcome = .ACTION_FAILED
                } else if result.unauthorizedSpeaker {
                    outcome = .UNAUTHORIZED_SPEAKER_BLOCKED
                } else if result.actionExecuted || (!result.response.isEmpty && result.wakeWordDetected) {
                    outcome = .ACTION_EXECUTED
                } else {
                    outcome = .AMBIENT_RECORDED
                }

                let entry = AudioRecordingEntry(
                    id: clipId,
                    createdAtIso: iso,
                    epochMs: utterance.startedEpochMs,
                    room: cfg.room,
                    assistantName: cfg.assistantName,
                    wavFileName: "\(clipId).wav",
                    durationMs: utterance.durationMs,
                    peakDbFs: utterance.peakDbFs,
                    transcript: finalTranscript.isEmpty ? "(audio clip)" : finalTranscript,
                    sttSource: result.ok ? result.sttSource : "apple-ondevice-stt",
                    wakeWordDetected: result.wakeWordDetected,
                    wakeTrigger: result.trigger,
                    commandQuery: result.query,
                    serverConnectedAtCapture: true,
                    actionStatus: outcome,
                    actionSkill: result.skill,
                    actionSummary: !result.actionDone.isEmpty ? result.actionDone : result.error,
                    assistantReply: result.response,
                    speakerId: result.speakerId,
                    speakerName: result.speakerName,
                    speakerConfidencePct: result.speakerConfidencePct
                )
                let saved = self.archiveStore.saveRecording(wavBytes: wavBytes, entryWithoutSize: entry, maxClips: cfg.retentionMaxClips, maxMb: cfg.retentionMaxMb)
                self.publishSseRecordingEvent(type: "recorded", entry: saved)
                self.status.livePartialTranscript = ""
                self.refreshArchive()

                if cfg.speakServerReplies, let replyWav = result.audioWavBytes, !replyWav.isEmpty {
                    self.speakWavWithEchoGate(replyWav)
                } else if self.status.running {
                    self.status.listeningState = .LISTENING
                    self.syncSnapshots()
                }
            }
        }
    }

    public func sendDirectCommand(_ query: String, completion: (@Sendable (Result<AudioRecordingEntry, Error>) -> Void)? = nil) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard status.actionsArmed else {
            completion?(.failure(NSError(domain: "RobOSAssistant", code: 409, userInfo: [NSLocalizedDescriptionKey: "RobOS Server is offline"])))
            return
        }

        let cfg = config
        let host = status.serverHost.isEmpty ? cfg.robosServerHost : status.serverHost
        status.listeningState = .PROCESSING_ACTION
        status.livePartialTranscript = "Running: \"\(trimmed)\"…"
        syncSnapshots()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let res = self.serverClient.executePhoneTurn(
                hostIp: host,
                port: cfg.robosServerPort,
                config: cfg,
                trigger: "Commander",
                query: trimmed,
                fullTranscript: "Commander, \(trimmed)"
            )
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let clipId = UUID().uuidString.lowercased()
                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                let iso = ISO8601DateFormatter().string(from: Date())
                let wavPayload = res.audioWavBytes ?? WavCodec.encodePcm16Mono(pcm16le: Data(count: 3200), sampleRate: cfg.sampleRate)
                let entry = AudioRecordingEntry(
                    id: clipId,
                    createdAtIso: iso,
                    epochMs: nowMs,
                    room: cfg.room,
                    assistantName: cfg.assistantName,
                    wavFileName: "\(clipId).wav",
                    durationMs: 1000,
                    peakDbFs: -12,
                    transcript: "Commander, \(trimmed)",
                    sttSource: "direct-prompt",
                    wakeWordDetected: true,
                    wakeTrigger: "Commander",
                    commandQuery: trimmed,
                    serverConnectedAtCapture: true,
                    actionStatus: res.ok ? .ACTION_EXECUTED : .ACTION_FAILED,
                    actionSkill: res.skill,
                    actionSummary: res.ok ? res.actionDone : res.error,
                    assistantReply: res.response
                )
                let saved = self.archiveStore.saveRecording(wavBytes: wavPayload, entryWithoutSize: entry, maxClips: cfg.retentionMaxClips, maxMb: cfg.retentionMaxMb)
                self.status.livePartialTranscript = ""
                self.publishSseRecordingEvent(type: "direct_action", entry: saved)
                self.refreshArchive()

                if res.ok, cfg.speakServerReplies, let replyWav = res.audioWavBytes, !replyWav.isEmpty {
                    self.speakWavWithEchoGate(replyWav)
                } else {
                    self.status.listeningState = self.status.running ? .LISTENING : .PAUSED
                    self.syncSnapshots()
                }

                if res.ok {
                    completion?(.success(saved))
                } else {
                    completion?(.failure(NSError(domain: "RobOSAssistant", code: 500, userInfo: [NSLocalizedDescriptionKey: res.error])))
                }
            }
        }
    }

    public func togglePlayRecording(_ id: String) {
        if status.activePlaybackId == id && speakerPlayer.isPlaying {
            speakerPlayer.stop()
            status.activePlaybackId = ""
            syncSnapshots()
            return
        }
        guard let url = archiveStore.getWavURL(idOrFileName: id),
              let data = try? Data(contentsOf: url) else { return }
        status.activePlaybackId = id
        snapshotBox.setEchoCooldownUntil(Date().addingTimeInterval(Double(max(1, data.count)) / 32000.0 + 0.6))
        syncSnapshots()
        speakerPlayer.playWavData(data) { [weak self] in
            Task { @MainActor [weak self] in
                self?.status.activePlaybackId = ""
                self?.syncSnapshots()
            }
        }
    }

    public func enrollSpeaker(recordingId: String, speakerName: String, completion: (@Sendable (Result<AudioRecordingEntry, Error>) -> Void)? = nil) {
        let host = status.serverHost.isEmpty ? config.robosServerHost : status.serverHost
        guard status.actionsArmed, !host.isEmpty else {
            completion?(.failure(NSError(domain: "RobOSAssistant", code: 409, userInfo: [NSLocalizedDescriptionKey: "Connect RobOS Server first"])))
            return
        }
        guard let wavURL = archiveStore.getWavURL(idOrFileName: recordingId),
              let wavData = try? Data(contentsOf: wavURL) else {
            completion?(.failure(NSError(domain: "RobOSAssistant", code: 404, userInfo: [NSLocalizedDescriptionKey: "WAV file missing"])))
            return
        }
        let port = config.robosServerPort
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let res = self.serverClient.enrollSpeakerWav(hostIp: host, port: port, speakerName: speakerName, wavBytes: wavData)
            let speakers = res.ok ? self.serverClient.fetchSpeakersInfo(hostIp: host, port: port) : nil
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if res.ok, let updated = self.archiveStore.updateRecording(id: recordingId, transform: { old in
                    var copy = old
                    copy.speakerId = res.speakerId
                    copy.speakerName = res.speakerName
                    copy.speakerConfidencePct = 100
                    return copy
                }) {
                    if let sp = speakers, sp.ok {
                        self.status.enrolledSpeakers = sp.enrolledNames
                        self.status.robosPeople = sp.robosPeopleNames
                    }
                    self.refreshArchive()
                    completion?(.success(updated))
                } else {
                    completion?(.failure(NSError(domain: "RobOSAssistant", code: 500, userInfo: [NSLocalizedDescriptionKey: res.error])))
                }
            }
        }
    }

    private func playWakeAckChime() {
        let chime = WavCodec.synthesizeChimeWav(sampleRate: 16000)
        snapshotBox.setEchoCooldownUntil(Date().addingTimeInterval(0.35))
        speakerPlayer.playWavData(chime, completion: nil)
    }

    public func speakWavWithEchoGate(_ wavData: Data) {
        let estSeconds = Double(max(1, wavData.count)) / 32000.0
        snapshotBox.setEchoCooldownUntil(Date().addingTimeInterval(estSeconds + 0.75))
        status.listeningState = .SPEAKING_REPLY
        syncSnapshots()
        speakerPlayer.playWavData(wavData) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.snapshotBox.setEchoCooldownUntil(Date().addingTimeInterval(0.45))
                self.status.listeningState = self.status.running ? .LISTENING : .PAUSED
                self.syncSnapshots()
            }
        }
    }

    private func publishSseRecordingEvent(type: String, entry: AudioRecordingEntry) {
        let dict: [String: Any] = [
            "type": type,
            "id": entry.id,
            "transcript": entry.transcript,
            "actionStatus": entry.actionStatus.rawValue,
            "assistantReply": entry.assistantReply,
            "speakerName": entry.speakerName,
            "speakerConfidencePct": entry.speakerConfidencePct,
            "createdAtIso": entry.createdAtIso,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: dict),
           let str = String(data: data, encoding: .utf8) {
            liveHub.publishSseJson(str)
        }
    }
}

#if canImport(Network)
extension AssistantCoordinator: LanServerBridge {
    nonisolated public func snapshotConfig() -> AssistantConfig {
        snapshotBox.getConfig()
    }

    nonisolated public func snapshotStatus() -> AssistantRuntimeStatus {
        snapshotBox.getStatus()
    }

    nonisolated public func handleRemoteConnect(host: String, port: Int) -> AssistantRuntimeStatus {
        Task { @MainActor in
            self.connectToServer(host: host, port: port)
        }
        return snapshotStatus()
    }

    nonisolated public func handleRemoteDisconnect() -> AssistantRuntimeStatus {
        Task { @MainActor in
            self.updateConfig { $0.robosServerEnabled = false }
        }
        return snapshotStatus()
    }

    nonisolated public func handleRemoteAsk(query: String, completion: @escaping @Sendable (Result<AudioRecordingEntry, Error>) -> Void) {
        Task { @MainActor in
            self.sendDirectCommand(query, completion: completion)
        }
    }

    nonisolated public func handleRemoteSpeak(wavBytes: Data, caption: String) {
        Task { @MainActor in
            self.speakWavWithEchoGate(wavBytes)
        }
    }

    nonisolated public func handleRemoteEnroll(recordingId: String, speakerName: String, completion: @escaping @Sendable (Result<AudioRecordingEntry, Error>) -> Void) {
        Task { @MainActor in
            self.enrollSpeaker(recordingId: recordingId, speakerName: speakerName, completion: completion)
        }
    }
}
#endif
#endif
