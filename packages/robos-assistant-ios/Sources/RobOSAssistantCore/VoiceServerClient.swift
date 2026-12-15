import Foundation
#if canImport(Darwin)
import Darwin
private let posixSockStream: Int32 = SOCK_STREAM
private let posixMsgNoSigPipe: Int32 = 0
#elseif canImport(Glibc)
import Glibc
private let posixSockStream: Int32 = Int32(SOCK_STREAM.rawValue)
private let posixMsgNoSigPipe: Int32 = Int32(MSG_NOSIGNAL)
#endif

public let DEFAULT_VOICE_SERVER_PORT: Int = 19188

public struct HubProbeDto: Codable {
    public var ok: Bool = false
    public var service: String? = nil
    public var hostname: String? = nil
    public var port: Int? = nil
    public var assistantState: String? = nil
    public var ttsEngine: String? = nil
    public var voice: String? = nil
}

public struct PhoneTurnInnerDto: Codable {
    public var response: String? = nil
    public var skill: String? = nil
    public var actionDone: String? = nil
}

public struct PhoneTurnDto: Codable {
    public var ok: Bool = false
    public var error: String? = nil
    public var response: String? = nil
    public var skill: String? = nil
    public var actionDone: String? = nil
    public var audioWavBase64: String? = nil
    public var audioDurationMs: Int64? = nil
    public var turn: PhoneTurnInnerDto? = nil
}

public struct ProcessAudioDto: Codable {
    public var type: String? = nil
    public var ok: Bool? = nil
    public var error: String? = nil
    public var isSpeech: Bool? = nil
    public var transcript: String? = nil
    public var sttSource: String? = nil
    public var wakeWordDetected: Bool? = nil
    public var greetingOnly: Bool? = nil
    public var actionExecuted: Bool? = nil
    public var unauthorizedSpeaker: Bool? = nil
    public var trigger: String? = nil
    public var query: String? = nil
    public var response: String? = nil
    public var skill: String? = nil
    public var actionDone: String? = nil
    public var speakerId: String? = nil
    public var speakerName: String? = nil
    public var speakerFullName: String? = nil
    public var speakerConfidencePct: Int? = nil
    public var audioWavBase64: String? = nil
    public var audioDurationMs: Int64? = nil
}

public struct WakeAckStreamEventDto: Codable {
    public var type: String? = nil
    public var ok: Bool? = nil
    public var trigger: String? = nil
    public var query: String? = nil
    public var transcript: String? = nil
}

public struct EnrolledSpeakerDto: Codable {
    public var speakerId: String? = nil
    public var name: String? = nil
    public var shortName: String? = nil
    public var sampleCount: Int? = nil
}

public struct RobosPersonDto: Codable {
    public var uid: String? = nil
    public var name: String? = nil
    public var shortName: String? = nil
}

public struct SpeakersInfoDto: Codable {
    public var ok: Bool = false
    public var engine: String? = nil
    public var speakers: [EnrolledSpeakerDto]? = nil
    public var robosPeople: [RobosPersonDto]? = nil
}

public struct EnrollSpeakerDto: Codable {
    public var ok: Bool = false
    public var error: String? = nil
    public var speakerId: String? = nil
    public var speakerName: String? = nil
    public var fullName: String? = nil
    public var sampleCount: Int? = nil
}

public struct ServerProbeResult: Equatable, Sendable {
    public let reachable: Bool
    public let hostIp: String
    public let port: Int
    public let hostname: String
    public let ttsEngine: String
    public let latencyMs: Int64

    public init(
        reachable: Bool,
        hostIp: String = "",
        port: Int = DEFAULT_VOICE_SERVER_PORT,
        hostname: String = "",
        ttsEngine: String = "",
        latencyMs: Int64 = -1
    ) {
        self.reachable = reachable
        self.hostIp = hostIp
        self.port = port
        self.hostname = hostname
        self.ttsEngine = ttsEngine
        self.latencyMs = latencyMs
    }
}

public struct ServerTurnResponse: Equatable, Sendable {
    public let ok: Bool
    public let response: String
    public let skill: String
    public let actionDone: String
    public let audioWavBytes: Data?
    public let error: String

    public init(
        ok: Bool,
        response: String = "",
        skill: String = "",
        actionDone: String = "",
        audioWavBytes: Data? = nil,
        error: String = ""
    ) {
        self.ok = ok
        self.response = response
        self.skill = skill
        self.actionDone = actionDone
        self.audioWavBytes = audioWavBytes
        self.error = error
    }
}

public struct ServerAudioProcessResult: Equatable, Sendable {
    public let ok: Bool
    public let isSpeech: Bool
    public let transcript: String
    public let sttSource: String
    public let wakeWordDetected: Bool
    public let greetingOnly: Bool
    public let actionExecuted: Bool
    public let unauthorizedSpeaker: Bool
    public let trigger: String
    public let query: String
    public let response: String
    public let skill: String
    public let actionDone: String
    public let speakerId: String
    public let speakerName: String
    public let speakerFullName: String
    public let speakerConfidencePct: Int
    public let audioWavBytes: Data?
    public let error: String

    public init(
        ok: Bool,
        isSpeech: Bool,
        transcript: String,
        sttSource: String,
        wakeWordDetected: Bool,
        greetingOnly: Bool,
        actionExecuted: Bool,
        unauthorizedSpeaker: Bool,
        trigger: String,
        query: String,
        response: String,
        skill: String,
        actionDone: String,
        speakerId: String,
        speakerName: String,
        speakerFullName: String,
        speakerConfidencePct: Int,
        audioWavBytes: Data?,
        error: String
    ) {
        self.ok = ok
        self.isSpeech = isSpeech
        self.transcript = transcript
        self.sttSource = sttSource
        self.wakeWordDetected = wakeWordDetected
        self.greetingOnly = greetingOnly
        self.actionExecuted = actionExecuted
        self.unauthorizedSpeaker = unauthorizedSpeaker
        self.trigger = trigger
        self.query = query
        self.response = response
        self.skill = skill
        self.actionDone = actionDone
        self.speakerId = speakerId
        self.speakerName = speakerName
        self.speakerFullName = speakerFullName
        self.speakerConfidencePct = speakerConfidencePct
        self.audioWavBytes = audioWavBytes
        self.error = error
    }
}

public struct ServerSpeakersInfo: Equatable, Sendable {
    public let ok: Bool
    public let engine: String
    public let enrolledNames: [String]
    public let robosPeopleNames: [String]
}

public struct ServerSpeakerEnrollResult: Equatable, Sendable {
    public let ok: Bool
    public let speakerId: String
    public let speakerName: String
    public let fullName: String
    public let sampleCount: Int
    public let error: String
}

public final class RobosVoiceServerClient: @unchecked Sendable {
    public init() {}

    public func probeServer(
        hostIp: String,
        port: Int = DEFAULT_VOICE_SERVER_PORT,
        timeoutMs: Int = 900,
        deviceUuid: String = "",
        assistantName: String = "",
        room: String = "",
        phonePort: Int = 8090
    ) -> ServerProbeResult {
        let cleanHost = hostIp.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty else { return ServerProbeResult(reachable: false) }
        let t0 = Date().timeIntervalSince1970

        var querySuffix = ""
        if !deviceUuid.isEmpty {
            let enc = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+?"))
            let u = deviceUuid.addingPercentEncoding(withAllowedCharacters: enc) ?? deviceUuid
            let n = assistantName.addingPercentEncoding(withAllowedCharacters: enc) ?? assistantName
            let r = room.addingPercentEncoding(withAllowedCharacters: enc) ?? room
            querySuffix = "?deviceUuid=\(u)&assistantName=\(n)&room=\(r)&phonePort=\(phonePort)"
        }

        if let (hubCode, hubBody) = rawHttp(
            hostIp: cleanHost,
            port: port,
            method: "GET",
            path: "/api/robos-assistant-hub\(querySuffix)",
            bodyJson: nil,
            connectTimeoutMs: timeoutMs,
            readTimeoutMs: timeoutMs
        ) {
            let latency = max(Int64(1), Int64((Date().timeIntervalSince1970 - t0) * 1000))
            if hubCode == 200 && hubBody.contains("robos-voice-server"),
               let data = hubBody.data(using: .utf8),
               let dto = try? JSONDecoder().decode(HubProbeDto.self, from: data) {
                return ServerProbeResult(
                    reachable: dto.ok,
                    hostIp: cleanHost,
                    port: port,
                    hostname: dto.hostname ?? cleanHost,
                    ttsEngine: dto.ttsEngine ?? "",
                    latencyMs: latency
                )
            }
        }

        if let (statusCode, statusBody) = rawHttp(
            hostIp: cleanHost,
            port: port,
            method: "GET",
            path: "/api/status",
            bodyJson: nil,
            connectTimeoutMs: timeoutMs,
            readTimeoutMs: timeoutMs
        ) {
            let latency = max(Int64(1), Int64((Date().timeIntervalSince1970 - t0) * 1000))
            if statusCode == 200 && statusBody.contains("assistantState"),
               let data = statusBody.data(using: .utf8),
               let dto = try? JSONDecoder().decode(HubProbeDto.self, from: data) {
                return ServerProbeResult(
                    reachable: dto.ok,
                    hostIp: cleanHost,
                    port: port,
                    hostname: cleanHost,
                    ttsEngine: dto.ttsEngine ?? "",
                    latencyMs: latency
                )
            }
        }

        return ServerProbeResult(reachable: false)
    }

    public func discoverServerHostIp(
        wifiIp: String,
        port: Int = DEFAULT_VOICE_SERVER_PORT,
        cachedHostIp: String = "",
        deviceUuid: String = "",
        assistantName: String = "",
        room: String = "",
        phonePort: Int = 8090
    ) -> ServerProbeResult? {
        let trimmedCached = cachedHostIp.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCached.isEmpty {
            let cached = probeServer(
                hostIp: trimmedCached,
                port: port,
                timeoutMs: 850,
                deviceUuid: deviceUuid,
                assistantName: assistantName,
                room: room,
                phonePort: phonePort
            )
            if cached.reachable { return cached }
        }

        let parts = wifiIp.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard parts.count == 4 else { return nil }
        let prefix = "\(parts[0]).\(parts[1]).\(parts[2])."
        let myOctet = Int(parts[3])

        // Probe high-likelihood RobOS server octets first (.25 standard RobOS Services host, .34, .10, .2, .100)
        let priorityOctets = [25, 34, 10, 2, 100, 20, 50]
        for oct in priorityOctets where oct != myOctet {
            let candidate = "\(prefix)\(oct)"
            if candidate == trimmedCached { continue }
            let fastProbe = probeServer(
                hostIp: candidate,
                port: port,
                timeoutMs: 850,
                deviceUuid: deviceUuid,
                assistantName: assistantName,
                room: room,
                phonePort: phonePort
            )
            if fastProbe.reachable { return fastProbe }
        }

        final class WinnerBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value: ServerProbeResult?
            func get() -> ServerProbeResult? {
                lock.lock(); defer { lock.unlock() }
                return value
            }
            func setIfNil(_ next: ServerProbeResult) {
                lock.lock(); defer { lock.unlock() }
                if value == nil { value = next }
            }
        }

        let box = WinnerBox()
        let group = DispatchGroup()
        let sem = DispatchSemaphore(value: 24)

        for octet in 1...254 where octet != myOctet && !priorityOctets.contains(octet) {
            sem.wait()
            if box.get() != nil {
                sem.signal()
                break
            }
            let candidate = "\(prefix)\(octet)"
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                defer {
                    sem.signal()
                    group.leave()
                }
                if box.get() != nil { return }

                let probe = self.probeServer(
                    hostIp: candidate,
                    port: port,
                    timeoutMs: 700,
                    deviceUuid: deviceUuid,
                    assistantName: assistantName,
                    room: room,
                    phonePort: phonePort
                )
                if probe.reachable {
                    box.setIfNil(probe)
                }
            }
        }
        group.wait()
        return box.get()
    }

    public func processUtteranceAudio(
        hostIp: String,
        port: Int = DEFAULT_VOICE_SERVER_PORT,
        config: AssistantConfig,
        wavBytes: Data,
        fallbackTranscript: String = "",
        followupArmed: Bool = false,
        armedTrigger: String = "",
        onWakeAck: ((String, String, String) -> Void)? = nil
    ) -> ServerAudioProcessResult {
        let cleanHost = hostIp.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty else {
            return makeAudioError("No RobOS Server host configured")
        }

        var dict: [String: Any] = [
            "deviceUuid": config.deviceUuid,
            "assistantName": config.assistantName,
            "room": config.room,
            "phonePort": config.port,
            "audioWavBase64": wavBytes.base64EncodedString(),
            "wakeWordEnabled": config.wakeWordEnabled,
            "requireAuthorizedSpeaker": config.requireAuthorizedSpeaker,
            "allowUnauthorizedCommands": !config.requireAuthorizedSpeaker,
            "followupArmed": followupArmed,
            "returnAudio": config.speakServerReplies,
            "speakOnServer": false,
            "ackStream": true,
        ]
        if !fallbackTranscript.isEmpty { dict["fallbackTranscript"] = fallbackTranscript }
        if !armedTrigger.isEmpty { dict["armedTrigger"] = armedTrigger }

        guard let bodyData = try? JSONSerialization.data(withJSONObject: dict),
              let bodyJson = String(data: bodyData, encoding: .utf8) else {
            return makeAudioError("Failed to encode audio payload")
        }

        var ackDelivered = false
        guard let (code, finalLine) = rawHttpNdjsonPost(
            hostIp: cleanHost,
            port: port,
            path: "/api/assistant/process-audio",
            bodyJson: bodyJson,
            connectTimeoutMs: 3000,
            readTimeoutMs: 45000,
            onJsonLine: { line in
                if line.contains("\"wake_ack\""),
                   let data = line.data(using: .utf8),
                   let ack = try? JSONDecoder().decode(WakeAckStreamEventDto.self, from: data),
                   ack.type == "wake_ack", !ackDelivered {
                    ackDelivered = true
                    let trig = (ack.trigger?.isEmpty == false) ? ack.trigger! : "Commander"
                    onWakeAck?(trig, ack.query ?? "", ack.transcript ?? "")
                }
            }
        ) else {
            return makeAudioError("Could not reach RobOS Voice Server at \(cleanHost):\(port)")
        }

        guard let finalData = finalLine.data(using: .utf8),
              let dto = try? JSONDecoder().decode(ProcessAudioDto.self, from: finalData) else {
            return makeAudioError("Invalid response from RobOS Server (HTTP \(code))")
        }

        guard (200...299).contains(code), dto.ok == true else {
            return makeAudioError(dto.error ?? "RobOS Server returned HTTP \(code)")
        }

        let queryText = dto.query ?? ""
        if !ackDelivered, dto.wakeWordDetected == true, dto.greetingOnly != true, !queryText.isEmpty {
            ackDelivered = true
            let trig = (dto.trigger?.isEmpty == false) ? dto.trigger! : "Commander"
            onWakeAck?(trig, queryText, dto.transcript ?? "")
        }

        let replyWav: Data?
        if let b64 = dto.audioWavBase64, !b64.isEmpty {
            replyWav = Data(base64Encoded: b64)
        } else {
            replyWav = nil
        }

        return ServerAudioProcessResult(
            ok: true,
            isSpeech: dto.isSpeech ?? false,
            transcript: dto.transcript ?? "",
            sttSource: (dto.sttSource?.isEmpty == false) ? dto.sttSource! : "robos-server-whisper",
            wakeWordDetected: dto.wakeWordDetected ?? false,
            greetingOnly: dto.greetingOnly ?? false,
            actionExecuted: dto.actionExecuted ?? false,
            unauthorizedSpeaker: dto.unauthorizedSpeaker ?? false,
            trigger: dto.trigger ?? "",
            query: queryText,
            response: dto.response ?? "",
            skill: dto.skill ?? "",
            actionDone: dto.actionDone ?? "",
            speakerId: dto.speakerId ?? "",
            speakerName: dto.speakerName ?? "",
            speakerFullName: dto.speakerFullName ?? "",
            speakerConfidencePct: dto.speakerConfidencePct ?? 0,
            audioWavBytes: replyWav,
            error: dto.error ?? ""
        )
    }

    public func executePhoneTurn(
        hostIp: String,
        port: Int = DEFAULT_VOICE_SERVER_PORT,
        config: AssistantConfig,
        trigger: String,
        query: String,
        fullTranscript: String
    ) -> ServerTurnResponse {
        let cleanHost = hostIp.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty else {
            return ServerTurnResponse(ok: false, error: "No RobOS Server host configured")
        }

        let dict: [String: Any] = [
            "deviceUuid": config.deviceUuid,
            "assistantName": config.assistantName,
            "room": config.room,
            "phonePort": config.port,
            "trigger": trigger,
            "query": query,
            "message": query,
            "fullTranscript": fullTranscript,
            "returnAudio": config.speakServerReplies,
            "speakOnServer": false,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let bodyJson = String(data: data, encoding: .utf8) else {
            return ServerTurnResponse(ok: false, error: "Failed to serialize request")
        }

        guard let (code, body) = rawHttp(
            hostIp: cleanHost,
            port: port,
            method: "POST",
            path: "/api/assistant/phone-turn",
            bodyJson: bodyJson,
            connectTimeoutMs: 3000,
            readTimeoutMs: 45000
        ) else {
            return ServerTurnResponse(ok: false, error: "Could not reach RobOS Server")
        }

        if code == 404,
           let (chatCode, chatBody) = rawHttp(
               hostIp: cleanHost,
               port: port,
               method: "POST",
               path: "/api/assistant/chat",
               bodyJson: bodyJson,
               connectTimeoutMs: 3000,
               readTimeoutMs: 45000
           ) {
            return parseTurnDto(code: chatCode, body: chatBody)
        }
        return parseTurnDto(code: code, body: body)
    }

    public func fetchSpeakersInfo(hostIp: String, port: Int = DEFAULT_VOICE_SERVER_PORT) -> ServerSpeakersInfo {
        let cleanHost = hostIp.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty,
              let (code, body) = rawHttp(
                  hostIp: cleanHost,
                  port: port,
                  method: "GET",
                  path: "/api/speakers",
                  bodyJson: nil,
                  connectTimeoutMs: 1500,
                  readTimeoutMs: 3000
              ),
              (200...299).contains(code),
              let data = body.data(using: .utf8),
              let dto = try? JSONDecoder().decode(SpeakersInfoDto.self, from: data),
              dto.ok else {
            return ServerSpeakersInfo(ok: false, engine: "", enrolledNames: [], robosPeopleNames: [])
        }
        let enrolled = (dto.speakers ?? []).compactMap { s -> String? in
            let v = (s.shortName?.isEmpty == false) ? s.shortName! : (s.name ?? "")
            return v.isEmpty ? nil : v
        }
        let people = (dto.robosPeople ?? []).compactMap { p -> String? in
            let v = (p.shortName?.isEmpty == false) ? p.shortName! : (p.name ?? "")
            return v.isEmpty ? nil : v
        }
        return ServerSpeakersInfo(ok: true, engine: dto.engine ?? "", enrolledNames: enrolled, robosPeopleNames: people)
    }

    public func enrollSpeakerWav(
        hostIp: String,
        port: Int = DEFAULT_VOICE_SERVER_PORT,
        speakerName: String,
        wavBytes: Data
    ) -> ServerSpeakerEnrollResult {
        let cleanHost = hostIp.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = speakerName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty else {
            return ServerSpeakerEnrollResult(ok: false, speakerId: "", speakerName: "", fullName: "", sampleCount: 0, error: "No RobOS Server host configured")
        }
        guard !cleanName.isEmpty else {
            return ServerSpeakerEnrollResult(ok: false, speakerId: "", speakerName: "", fullName: "", sampleCount: 0, error: "Speaker name is required")
        }
        let dict: [String: Any] = [
            "name": cleanName,
            "audioWavBase64": wavBytes.base64EncodedString(),
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: dict),
              let bodyJson = String(data: bodyData, encoding: .utf8),
              let (code, body) = rawHttp(
                  hostIp: cleanHost,
                  port: port,
                  method: "POST",
                  path: "/api/speakers/enroll",
                  bodyJson: bodyJson,
                  connectTimeoutMs: 2500,
                  readTimeoutMs: 15000
              ),
              let respData = body.data(using: .utf8),
              let dto = try? JSONDecoder().decode(EnrollSpeakerDto.self, from: respData) else {
            return ServerSpeakerEnrollResult(ok: false, speakerId: "", speakerName: "", fullName: "", sampleCount: 0, error: "Speaker enrollment failed")
        }
        guard (200...299).contains(code), dto.ok else {
            return ServerSpeakerEnrollResult(ok: false, speakerId: "", speakerName: "", fullName: "", sampleCount: 0, error: dto.error ?? "Speaker enrollment failed")
        }
        let sName = (dto.speakerName?.isEmpty == false) ? dto.speakerName! : cleanName
        return ServerSpeakerEnrollResult(
            ok: true,
            speakerId: dto.speakerId ?? "",
            speakerName: sName,
            fullName: (dto.fullName?.isEmpty == false) ? dto.fullName! : sName,
            sampleCount: dto.sampleCount ?? 1,
            error: ""
        )
    }

    private func parseTurnDto(code: Int, body: String) -> ServerTurnResponse {
        guard let data = body.data(using: .utf8),
              let dto = try? JSONDecoder().decode(PhoneTurnDto.self, from: data) else {
            return ServerTurnResponse(ok: false, error: "Invalid response from RobOS Server (HTTP \(code))")
        }
        guard (200...299).contains(code), dto.ok else {
            return ServerTurnResponse(ok: false, error: dto.error ?? "RobOS Server returned HTTP \(code)")
        }
        let wav = (dto.audioWavBase64?.isEmpty == false) ? Data(base64Encoded: dto.audioWavBase64!) : nil
        let resp = (dto.response?.isEmpty == false) ? dto.response! : (dto.turn?.response ?? "")
        let skill = (dto.skill?.isEmpty == false) ? dto.skill! : (dto.turn?.skill ?? "")
        let done = (dto.actionDone?.isEmpty == false) ? dto.actionDone! : (dto.turn?.actionDone ?? "")
        return ServerTurnResponse(ok: true, response: resp, skill: skill, actionDone: done, audioWavBytes: wav)
    }

    private func makeAudioError(_ msg: String) -> ServerAudioProcessResult {
        ServerAudioProcessResult(
            ok: false, isSpeech: false, transcript: "", sttSource: "",
            wakeWordDetected: false, greetingOnly: false, actionExecuted: false,
            unauthorizedSpeaker: false, trigger: "", query: "", response: "",
            skill: "", actionDone: "", speakerId: "", speakerName: "",
            speakerFullName: "", speakerConfidencePct: 0, audioWavBytes: nil, error: msg
        )
    }

    // MARK: - POSIX Non-Blocking Connect + HTTP/1.0 Helpers

    private func openConnectedSocket(hostIp: String, port: Int, connectTimeoutMs: Int, readTimeoutMs: Int) -> Int32? {
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        guard inet_pton(AF_INET, hostIp, &addr.sin_addr) == 1 else { return nil }

        let fd = socket(AF_INET, posixSockStream, 0)
        guard fd >= 0 else { return nil }

        #if canImport(Darwin)
        var noSigPipe: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        #endif

        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if rc != 0 {
            if errno != EINPROGRESS {
                close(fd)
                return nil
            }
            var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            let prc = poll(&pfd, 1, Int32(max(50, connectTimeoutMs)))
            if prc <= 0 {
                close(fd)
                return nil
            }
            var soErr: Int32 = 0
            var len = socklen_t(MemoryLayout<Int32>.size)
            if getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &len) != 0 || soErr != 0 {
                close(fd)
                return nil
            }
        }

        _ = fcntl(fd, F_SETFL, flags)
        let sec = readTimeoutMs / 1000
        let usec = (readTimeoutMs % 1000) * 1000
        #if canImport(Darwin)
        var tv = timeval(tv_sec: sec, tv_usec: Int32(usec))
        #else
        var tv = timeval(tv_sec: sec, tv_usec: Int(usec))
        #endif
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        return fd
    }

    private func sendAll(_ fd: Int32, data: Data) -> Bool {
        return data.withUnsafeBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress else { return true }
            var sent = 0
            while sent < data.count {
                let n = send(fd, base.advanced(by: sent), data.count - sent, posixMsgNoSigPipe)
                if n <= 0 { return false }
                sent += n
            }
            return true
        }
    }

    private func rawHttp(
        hostIp: String,
        port: Int,
        method: String,
        path: String,
        bodyJson: String?,
        connectTimeoutMs: Int,
        readTimeoutMs: Int
    ) -> (Int, String)? {
        guard let fd = openConnectedSocket(hostIp: hostIp, port: port, connectTimeoutMs: connectTimeoutMs, readTimeoutMs: readTimeoutMs) else {
            return nil
        }
        defer { close(fd) }

        let bodyData = bodyJson?.data(using: .utf8) ?? Data()
        var head = "\(method) \(path) HTTP/1.0\r\nHost: \(hostIp):\(port)\r\nConnection: close\r\nAccept: application/json\r\n"
        if bodyJson != nil {
            head += "Content-Type: application/json; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\n"
        }
        head += "\r\n"

        guard let headData = head.data(using: .utf8), sendAll(fd, data: headData) else { return nil }
        if !bodyData.isEmpty, !sendAll(fd, data: bodyData) { return nil }

        var all = Data()
        var buf = [UInt8](repeating: 0, count: 8192)
        while true {
            let n = recv(fd, &buf, buf.count, 0)
            if n <= 0 { break }
            all.append(buf, count: n)
        }
        return splitHttpResponse(all)
    }

    private func rawHttpNdjsonPost(
        hostIp: String,
        port: Int,
        path: String,
        bodyJson: String,
        connectTimeoutMs: Int,
        readTimeoutMs: Int,
        onJsonLine: (String) -> Void
    ) -> (Int, String)? {
        guard let fd = openConnectedSocket(hostIp: hostIp, port: port, connectTimeoutMs: connectTimeoutMs, readTimeoutMs: readTimeoutMs) else {
            return nil
        }
        defer { close(fd) }

        let bodyData = bodyJson.data(using: .utf8) ?? Data()
        let head = "POST \(path) HTTP/1.0\r\nHost: \(hostIp):\(port)\r\nConnection: close\r\nAccept: application/x-ndjson, application/json\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\n\r\n"
        guard let headData = head.data(using: .utf8),
              sendAll(fd, data: headData),
              sendAll(fd, data: bodyData) else {
            return nil
        }

        var rawHeader = Data()
        var headerDone = false
        var lineBuf = Data()
        var lastJsonLine = ""
        var statusCode = 0
        var chunk = [UInt8](repeating: 0, count: 2048)

        func flushLine() {
            guard !lineBuf.isEmpty else { return }
            let s = (String(data: lineBuf, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            lineBuf.removeAll(keepingCapacity: true)
            if s.hasPrefix("{") {
                onJsonLine(s)
                lastJsonLine = s
            }
        }

        while true {
            let n = recv(fd, &chunk, chunk.count, 0)
            if n <= 0 {
                flushLine()
                break
            }
            for idx in 0..<n {
                let b = chunk[idx]
                if !headerDone {
                    rawHeader.append(b)
                    let c = rawHeader.count
                    if c >= 4,
                       rawHeader[c - 4] == 13, rawHeader[c - 3] == 10,
                       rawHeader[c - 2] == 13, rawHeader[c - 1] == 10 {
                        headerDone = true
                        let hStr = String(data: rawHeader, encoding: .isoLatin1) ?? ""
                        let first = hStr.split(whereSeparator: \.isNewline).first ?? ""
                        let tokens = first.split(separator: " ")
                        if tokens.count >= 2 { statusCode = Int(tokens[1]) ?? 0 }
                    }
                } else {
                    if b == 10 {
                        flushLine()
                    } else if b != 13 {
                        lineBuf.append(b)
                    }
                }
            }
        }
        return (statusCode, lastJsonLine)
    }

    private func splitHttpResponse(_ raw: Data) -> (Int, String)? {
        let sep = Data([13, 10, 13, 10])
        guard let range = raw.range(of: sep) else { return nil }
        let headStr = String(data: raw.subdata(in: 0..<range.lowerBound), encoding: .isoLatin1) ?? ""
        let firstLine = headStr.split(whereSeparator: \.isNewline).first ?? ""
        let parts = firstLine.split(separator: " ")
        let code = parts.count >= 2 ? (Int(parts[1]) ?? 0) : 0
        let bodyData = raw.subdata(in: range.upperBound..<raw.count)
        let bodyStr = String(data: bodyData, encoding: .utf8) ?? ""
        return (code, bodyStr)
    }
}
