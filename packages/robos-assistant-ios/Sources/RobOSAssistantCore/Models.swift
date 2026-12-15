import Foundation

public let DEFAULT_ROOMS: [String] = [
    "Living Room",
    "Office",
    "Kitchen",
    "Bedroom",
    "Entryway",
    "Studio",
    "Nursery",
    "Garage",
    "Workshop",
]

public struct AssistantConfig: Codable, Equatable, Sendable {
    public var deviceUuid: String
    public var assistantName: String
    public var room: String
    public var enabled: Bool
    public var port: Int
    public var sampleRate: Int
    public var vadSensitivity: Int
    public var silenceHangMs: Int
    public var preRollMs: Int
    public var maxClipSeconds: Int
    public var recordAllSpeech: Bool
    public var saveNonSpeechNoise: Bool
    public var wakeWordEnabled: Bool
    public var requireAuthorizedSpeaker: Bool
    public var robosServerEnabled: Bool
    public var robosServerHost: String
    public var robosServerPort: Int
    public var speakServerReplies: Bool
    public var retentionMaxClips: Int
    public var retentionMaxMb: Int
    public var authEnabled: Bool
    public var username: String
    public var autoStartOnBoot: Bool
    public var keepScreenAwake: Bool

    public init(
        deviceUuid: String = UUID().uuidString,
        assistantName: String = "RobOS Voice Assistant",
        room: String = "Living Room",
        enabled: Bool = true,
        port: Int = 8090,
        sampleRate: Int = 16000,
        vadSensitivity: Int = 60,
        silenceHangMs: Int = 1050,
        preRollMs: Int = 400,
        maxClipSeconds: Int = 45,
        recordAllSpeech: Bool = true,
        saveNonSpeechNoise: Bool = false,
        wakeWordEnabled: Bool = true,
        requireAuthorizedSpeaker: Bool = true,
        robosServerEnabled: Bool = true,
        robosServerHost: String = "",
        robosServerPort: Int = 19188,
        speakServerReplies: Bool = true,
        retentionMaxClips: Int = 500,
        retentionMaxMb: Int = 512,
        authEnabled: Bool = false,
        username: String = "admin",
        autoStartOnBoot: Bool = true,
        keepScreenAwake: Bool = false
    ) {
        self.deviceUuid = deviceUuid
        self.assistantName = assistantName
        self.room = room
        self.enabled = enabled
        self.port = port
        self.sampleRate = sampleRate
        self.vadSensitivity = vadSensitivity
        self.silenceHangMs = silenceHangMs
        self.preRollMs = preRollMs
        self.maxClipSeconds = maxClipSeconds
        self.recordAllSpeech = recordAllSpeech
        self.saveNonSpeechNoise = saveNonSpeechNoise
        self.wakeWordEnabled = wakeWordEnabled
        self.requireAuthorizedSpeaker = requireAuthorizedSpeaker
        self.robosServerEnabled = robosServerEnabled
        self.robosServerHost = robosServerHost
        self.robosServerPort = robosServerPort
        self.speakServerReplies = speakServerReplies
        self.retentionMaxClips = retentionMaxClips
        self.retentionMaxMb = retentionMaxMb
        self.authEnabled = authEnabled
        self.username = username
        self.autoStartOnBoot = autoStartOnBoot
        self.keepScreenAwake = keepScreenAwake
    }

    public func sanitized() -> AssistantConfig {
        var copy = self
        let trimmedUuid = copy.deviceUuid.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.deviceUuid = trimmedUuid.isEmpty ? UUID().uuidString : trimmedUuid
        let trimmedName = String(copy.assistantName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        copy.assistantName = (trimmedName.isEmpty || trimmedName == "RobOS iPad Assistant") ? "RobOS Voice Assistant" : trimmedName
        let trimmedRoom = String(copy.room.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
        copy.room = trimmedRoom.isEmpty ? "Living Room" : trimmedRoom
        copy.port = min(65535, max(1024, copy.port))
        copy.sampleRate = 16000
        copy.vadSensitivity = min(100, max(1, copy.vadSensitivity))
        copy.silenceHangMs = min(4000, max(200, copy.silenceHangMs))
        copy.preRollMs = min(1500, max(160, copy.preRollMs))
        copy.maxClipSeconds = min(300, max(10, copy.maxClipSeconds))
        copy.robosServerHost = String(copy.robosServerHost.trimmingCharacters(in: .whitespacesAndNewlines).prefix(128))
        copy.robosServerPort = min(65535, max(1, copy.robosServerPort))
        copy.retentionMaxClips = min(5000, max(10, copy.retentionMaxClips))
        copy.retentionMaxMb = min(8192, max(32, copy.retentionMaxMb))
        let trimmedUser = String(copy.username.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        copy.username = trimmedUser.isEmpty ? "admin" : trimmedUser
        return copy
    }
}

public final class FileConfigStore {
    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load(defaultModelName: String = "RobOS Voice Assistant") -> AssistantConfig {
        let fm = FileManager.default
        if !fm.fileExists(atPath: fileURL.path) {
            let initial = AssistantConfig(assistantName: defaultModelName).sanitized()
            return save(initial)
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let raw = try JSONDecoder().decode(AssistantConfig.self, from: data)
            let hadLegacyName = raw.assistantName.trimmingCharacters(in: .whitespacesAndNewlines) == "RobOS iPad Assistant"
            var loaded = raw.sanitized()
            if loaded.silenceHangMs == 420 || hadLegacyName {
                if loaded.silenceHangMs == 420 {
                    loaded.silenceHangMs = 1050
                    loaded.preRollMs = 400
                }
                return save(loaded)
            }
            return loaded
        } catch {
            return AssistantConfig(assistantName: defaultModelName).sanitized()
        }
    }

    @discardableResult
    public func save(_ config: AssistantConfig) -> AssistantConfig {
        let clean = config.sanitized()
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(clean) {
            let tmp = dir.appendingPathComponent("\(fileURL.lastPathComponent).tmp")
            try? data.write(to: tmp, options: .atomic)
            _ = try? FileManager.default.replaceItemAt(fileURL, withItemAt: tmp)
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
        return clean
    }
}

public protocol AuthVault: AnyObject, Sendable {
    func getPassword() -> String
    func setPassword(_ password: String)
}

public final class MemoryAuthVault: AuthVault, @unchecked Sendable {
    private let lock = NSLock()
    private var pw: String

    public init(initial: String = "") {
        self.pw = initial
    }

    public func getPassword() -> String {
        lock.lock()
        defer { lock.unlock() }
        return pw
    }

    public func setPassword(_ password: String) {
        lock.lock()
        pw = password
        lock.unlock()
    }
}

public enum ListeningState: String, Codable, Sendable {
    case LISTENING
    case RECORDING_SPEECH
    case AWAITING_QUERY
    case PROCESSING_ACTION
    case SPEAKING_REPLY
    case STARTING
    case PERMISSION_NEEDED
    case PAUSED
    case ERROR

    public var label: String {
        switch self {
        case .LISTENING: return "Listening 24/7"
        case .RECORDING_SPEECH: return "Recording Speech"
        case .AWAITING_QUERY: return "Wake Word — Listening for Command"
        case .PROCESSING_ACTION: return "Running RobOS Action…"
        case .SPEAKING_REPLY: return "Speaking Reply"
        case .STARTING: return "Starting Microphone…"
        case .PERMISSION_NEEDED: return "Microphone Permission Needed"
        case .PAUSED: return "Paused"
        case .ERROR: return "Microphone Error"
        }
    }
}

public enum ServerConnectionState: String, Codable, Sendable {
    case CONNECTED
    case DISCOVERING
    case OFFLINE_RECORDER_ONLY
    case DISABLED_RECORDER_ONLY

    public var label: String {
        switch self {
        case .CONNECTED: return "RobOS Server Connected — Actions Active"
        case .DISCOVERING: return "Searching for RobOS Server…"
        case .OFFLINE_RECORDER_ONLY: return "RobOS Server Offline — Recording Audio & Text Only"
        case .DISABLED_RECORDER_ONLY: return "Server Disabled — Recording Audio & Text Only"
        }
    }
}

public enum OfflineSttState: String, Codable, Sendable {
    case READY
    case DOWNLOADING
    case NOT_INSTALLED
    case ERROR

    public var label: String {
        switch self {
        case .READY: return "Offline STT Ready (Apple On-Device Neural)"
        case .DOWNLOADING: return "Preparing Offline STT…"
        case .NOT_INSTALLED: return "Speech Permission Needed"
        case .ERROR: return "Offline STT Error"
        }
    }
}

public enum ActionOutcomeStatus: String, Codable, Sendable {
    case AMBIENT_RECORDED
    case SERVER_OFFLINE_RECORDED_ONLY
    case ACTION_EXECUTED
    case UNAUTHORIZED_SPEAKER_BLOCKED
    case ACTION_FAILED

    public var label: String {
        switch self {
        case .AMBIENT_RECORDED: return "Audio + Text Saved"
        case .SERVER_OFFLINE_RECORDED_ONLY: return "Server Offline — Recorded Only (No Action)"
        case .ACTION_EXECUTED: return "Action Executed on RobOS Server"
        case .UNAUTHORIZED_SPEAKER_BLOCKED: return "Blocked — Unauthorized Voice"
        case .ACTION_FAILED: return "Server Error — Audio + Text Saved"
        }
    }
}

public enum RecordingFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case ALL
    case IDENTIFIED_SPEAKERS
    case WAKE_COMMANDS
    case ACTIONS_EXECUTED
    case OFFLINE_ONLY

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .ALL: return "All"
        case .IDENTIFIED_SPEAKERS: return "Identified Voices"
        case .WAKE_COMMANDS: return "Wake Word"
        case .ACTIONS_EXECUTED: return "Actions Run"
        case .OFFLINE_ONLY: return "Offline Recorded"
        }
    }
}

public struct AudioRecordingEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var createdAtIso: String
    public var epochMs: Int64
    public var room: String
    public var assistantName: String
    public var wavFileName: String
    public var durationMs: Int64
    public var sizeBytes: Int64
    public var peakDbFs: Float
    public var transcript: String
    public var sttSource: String
    public var wakeWordDetected: Bool
    public var wakeTrigger: String
    public var commandQuery: String
    public var serverConnectedAtCapture: Bool
    public var actionStatus: ActionOutcomeStatus
    public var actionSkill: String
    public var actionSummary: String
    public var assistantReply: String
    public var speakerId: String
    public var speakerName: String
    public var speakerConfidencePct: Int

    public init(
        id: String,
        createdAtIso: String,
        epochMs: Int64,
        room: String,
        assistantName: String,
        wavFileName: String,
        durationMs: Int64,
        sizeBytes: Int64 = 0,
        peakDbFs: Float,
        transcript: String,
        sttSource: String = "apple-ondevice-stt",
        wakeWordDetected: Bool = false,
        wakeTrigger: String = "",
        commandQuery: String = "",
        serverConnectedAtCapture: Bool = false,
        actionStatus: ActionOutcomeStatus = .AMBIENT_RECORDED,
        actionSkill: String = "",
        actionSummary: String = "",
        assistantReply: String = "",
        speakerId: String = "",
        speakerName: String = "",
        speakerConfidencePct: Int = 0
    ) {
        self.id = id
        self.createdAtIso = createdAtIso
        self.epochMs = epochMs
        self.room = room
        self.assistantName = assistantName
        self.wavFileName = wavFileName
        self.durationMs = durationMs
        self.sizeBytes = sizeBytes
        self.peakDbFs = peakDbFs
        self.transcript = transcript
        self.sttSource = sttSource
        self.wakeWordDetected = wakeWordDetected
        self.wakeTrigger = wakeTrigger
        self.commandQuery = commandQuery
        self.serverConnectedAtCapture = serverConnectedAtCapture
        self.actionStatus = actionStatus
        self.actionSkill = actionSkill
        self.actionSummary = actionSummary
        self.assistantReply = assistantReply
        self.speakerId = speakerId
        self.speakerName = speakerName
        self.speakerConfidencePct = speakerConfidencePct
    }
}

public struct AssistantRuntimeStatus: Equatable, Sendable {
    public var running: Bool = false
    public var listeningState: ListeningState = .PAUSED
    public var errorMessage: String = ""
    public var wifiConnected: Bool = false
    public var wifiIp: String = ""
    public var port: Int = 8090
    public var rmsDbFs: Float = -90
    public var peakDbFs: Float = -90
    public var noiseFloorDbFs: Float = -72
    public var vadSpeechActive: Bool = false
    public var waveformBars: [Float] = Array(repeating: 0.04, count: 16)
    public var livePartialTranscript: String = ""
    public var offlineSttState: OfflineSttState = .NOT_INSTALLED
    public var offlineSttProgressPct: Int = 0
    public var offlineSttStatusDetail: String = ""
    public var serverState: ServerConnectionState = .OFFLINE_RECORDER_ONLY
    public var serverHost: String = ""
    public var serverPort: Int = 19188
    public var serverHostname: String = ""
    public var serverTtsEngine: String = ""
    public var serverLatencyMs: Int64 = -1
    public var lastServerCheckIso: String = ""
    public var totalRecordings: Int = 0
    public var totalStorageBytes: Int64 = 0
    public var actionsExecutedCount: Int = 0
    public var offlineRecordedCommandsCount: Int = 0
    public var activeListeners: Int = 0
    public var uptimeSeconds: Int64 = 0
    public var batteryPercent: Int = -1
    public var charging: Bool = false
    public var activePlaybackId: String = ""
    public var enrolledSpeakers: [String] = []
    public var robosPeople: [String] = []

    public init() {}

    public var actionsArmed: Bool {
        serverState == .CONNECTED
    }

    public var baseUrl: String? {
        let trimmed = wifiIp.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : "http://\(trimmed):\(port)"
    }

    public var audioStreamUrl: String? {
        baseUrl.map { "\($0)/audio.wav" }
    }

    public var sseStreamUrl: String? {
        baseUrl.map { "\($0)/api/stream" }
    }
}
