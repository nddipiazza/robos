import Foundation
import RobOSFlightCore

#if canImport(SwiftUI)
import SwiftUI

@MainActor
public final class FlightStore: ObservableObject {
    private static let serverURLKey = "robos_nearby_flight_server_url"

    @Published public var serverURL: String
    @Published public var status: FlightServiceStatus?
    @Published public var speakers: [SmartSpeaker] = []
    @Published public var isLoading: Bool = false
    @Published public var isBusyAction: Bool = false
    @Published public var connectionError: String?
    @Published public var toastMessage: String?

    // Editable Setup & Settings form state
    @Published public var addressInput: String = ""
    @Published public var resolvedDisplayName: String = ""
    @Published public var resolvedProvider: String = ""
    @Published public var latInput: String = ""
    @Published public var lonInput: String = ""
    @Published public var geocodeCandidates: [GeocodeCandidate] = []
    @Published public var selectedSpeakerTarget: String = ""
    @Published public var selectedVoice: String = "af_heart"
    @Published public var selectedStyle: String = "detailed"
    @Published public var prependChime: Bool = true
    @Published public var overrideVolumeEnabled: Bool = false
    @Published public var overrideVolumePercent: Double = 70
    @Published public var maxDistanceMiles: Double = 3.0
    @Published public var radarRadiusMiles: Double = 15.0
    @Published public var maxAltitudeFeet: Int = 12000
    @Published public var minAltitudeFeet: Int = 300
    @Published public var pollIntervalSeconds: Int = 30
    @Published public var adaptivePolling: Bool = true
    @Published public var cooldownMinutes: Int = 15
    @Published public var apiProvider: String = "auto"
    @Published public var commercialOnly: Bool = false
    @Published public var lookupRoutes: Bool = true
    @Published public var quietHoursEnabled: Bool = false
    @Published public var quietStart: String = "22:00"
    @Published public var quietEnd: String = "07:00"
    @Published public var enableAfterSave: Bool = true

    private var formHydrated: Bool = false
    private var refreshTask: Task<Void, Never>?
    private let session: URLSession

    public init(defaultHostIp: String = "192.168.1.25") {
        let fallback = defaultHostIp.isEmpty
            ? "http://192.168.1.25:19240"
            : "http://\(defaultHostIp):19240"
        let saved = UserDefaults.standard.string(forKey: Self.serverURLKey) ?? fallback
        self.serverURL = FlightFormatting.normalizeServerURL(saved, fallback: fallback)

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 20
        self.session = URLSession(configuration: cfg)
    }

    public func startAutoRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            guard let self else { return }
            await self.refreshStatus(forceHydrate: true)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if Task.isCancelled { break }
                await self.refreshStatus(forceHydrate: false)
            }
        }
    }

    public func stopAutoRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    public func showToast(_ msg: String) {
        toastMessage = msg
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if self?.toastMessage == msg {
                self?.toastMessage = nil
            }
        }
    }

    public func updateServerURL(_ newURL: String) async {
        serverURL = FlightFormatting.normalizeServerURL(newURL)
        UserDefaults.standard.set(serverURL, forKey: Self.serverURLKey)
        formHydrated = false
        await refreshStatus(forceHydrate: true)
    }

    private func request<T: Decodable>(
        path: String,
        method: String = "GET",
        body: [String: Any]? = nil,
        timeout: TimeInterval = 12
    ) async throws -> T {
        let base = FlightFormatting.normalizeServerURL(serverURL)
        guard let url = URL(string: "\(base)\(path)") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, _) = try await session.data(for: req)
        return try JSONDecoder().decode(T.self, from: data)
    }

    public func refreshStatus(forceHydrate: Bool = false) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let st: FlightServiceStatus = try await request(path: "/api/status")
            self.status = st
            self.connectionError = nil
            if let spks = st.speakers {
                self.speakers = spks
            }
            if !formHydrated || forceHydrate {
                hydrateForm(from: st.config)
            }
        } catch {
            self.connectionError = "Cannot reach Nearby Flight Service at \(serverURL): \(error.localizedDescription)"
        }
    }

    private func hydrateForm(from cfg: FlightServiceConfig) {
        formHydrated = true
        addressInput = cfg.location.streetAddress
        resolvedDisplayName = cfg.location.displayName
        resolvedProvider = cfg.location.geocodeProvider ?? ""
        latInput = cfg.location.lat.map { String(format: "%.5f", $0) } ?? ""
        lonInput = cfg.location.lon.map { String(format: "%.5f", $0) } ?? ""
        selectedSpeakerTarget = cfg.speaker.target
        selectedVoice = cfg.speaker.voice
        selectedStyle = cfg.detection.announcementStyle
        prependChime = cfg.speaker.prependChime
        if let vol = cfg.speaker.volume {
            overrideVolumeEnabled = true
            overrideVolumePercent = min(100, max(0, vol))
        } else {
            overrideVolumeEnabled = false
            overrideVolumePercent = 70
        }
        maxDistanceMiles = cfg.detection.maxDistanceMiles
        radarRadiusMiles = cfg.detection.radarRadiusMiles
        maxAltitudeFeet = cfg.detection.maxAltitudeFeet
        minAltitudeFeet = cfg.detection.minAltitudeFeet
        pollIntervalSeconds = cfg.detection.pollIntervalSeconds
        adaptivePolling = cfg.detection.adaptivePolling ?? true
        cooldownMinutes = cfg.detection.cooldownMinutes
        apiProvider = cfg.detection.apiProvider
        commercialOnly = cfg.detection.commercialOnly
        lookupRoutes = cfg.detection.lookupRoutes
        quietHoursEnabled = cfg.quietHours.enabled
        quietStart = cfg.quietHours.start
        quietEnd = cfg.quietHours.end
        enableAfterSave = cfg.configured ? cfg.enabled : true
    }

    public func geocodeAddress() async {
        let q = addressInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            showToast("Enter a street address first.")
            return
        }
        isBusyAction = true
        defer { isBusyAction = false }
        do {
            let res: GeocodeResponse = try await request(path: "/api/geocode", method: "POST", body: ["address": q])
            if res.ok, let lat = res.lat, let lon = res.lon {
                latInput = String(format: "%.5f", lat)
                lonInput = String(format: "%.5f", lon)
                resolvedDisplayName = res.displayName ?? q
                resolvedProvider = res.provider ?? ""
                geocodeCandidates = res.candidates ?? []
                showToast("Location found! Tap Save & Activate Service.")
            } else {
                showToast(res.error ?? "Address not found.")
            }
        } catch {
            showToast("Geocode failed: \(error.localizedDescription)")
        }
    }

    public func selectCandidate(_ cand: GeocodeCandidate) {
        latInput = String(format: "%.5f", cand.lat)
        lonInput = String(format: "%.5f", cand.lon)
        resolvedDisplayName = cand.displayName
        resolvedProvider = cand.provider ?? ""
        geocodeCandidates = []
    }

    public func saveConfig() async -> Bool {
        let addr = addressInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !addr.isEmpty else {
            showToast("Please enter your street address.")
            return false
        }
        guard !selectedSpeakerTarget.isEmpty else {
            showToast("Please select a Smart Speaker.")
            return false
        }

        isBusyAction = true
        defer { isBusyAction = false }

        let targetName: String
        if selectedSpeakerTarget == "all" {
            targetName = "All Home Smart Speakers"
        } else {
            targetName = speakers.first(where: { $0.ip == selectedSpeakerTarget })?.name ?? selectedSpeakerTarget
        }

        var locDict: [String: Any] = [
            "streetAddress": addr,
            "displayName": resolvedDisplayName.isEmpty ? addr : resolvedDisplayName,
        ]
        if let lat = Double(latInput), let lon = Double(lonInput) {
            locDict["lat"] = lat
            locDict["lon"] = lon
        }
        if !resolvedProvider.isEmpty {
            locDict["geocodeProvider"] = resolvedProvider
        }

        let payload: [String: Any] = [
            "configured": true,
            "enabled": enableAfterSave,
            "location": locDict,
            "speaker": [
                "target": selectedSpeakerTarget,
                "targetName": targetName,
                "voice": selectedVoice,
                "engine": selectedVoice.hasPrefix("en_US-") ? "piper" : "kokoro",
                "prependChime": prependChime,
                "volume": overrideVolumeEnabled ? Int(overrideVolumePercent.rounded()) : NSNull(),
            ],
            "detection": [
                "maxDistanceMiles": maxDistanceMiles,
                "radarRadiusMiles": max(radarRadiusMiles, maxDistanceMiles),
                "maxAltitudeFeet": maxAltitudeFeet,
                "minAltitudeFeet": minAltitudeFeet,
                "pollIntervalSeconds": pollIntervalSeconds,
                "adaptivePolling": adaptivePolling,
                "cooldownMinutes": cooldownMinutes,
                "apiProvider": apiProvider,
                "commercialOnly": commercialOnly,
                "lookupRoutes": lookupRoutes,
                "announcementStyle": selectedStyle,
            ],
            "quietHours": [
                "enabled": quietHoursEnabled,
                "start": quietStart,
                "end": quietEnd,
            ],
        ]

        do {
            let res: ConfigActionResponse = try await request(path: "/api/config", method: "PUT", body: payload)
            if res.ok {
                if let st = res.status {
                    status = st
                    hydrateForm(from: st.config)
                } else {
                    await refreshStatus(forceHydrate: true)
                }
                showToast("Configuration saved! Monitoring overhead flights.")
                return true
            } else {
                showToast(res.error ?? "Failed to save configuration.")
                return false
            }
        } catch {
            showToast("Save error: \(error.localizedDescription)")
            return false
        }
    }

    public func toggleEnabled() async {
        guard let st = status, st.configured else { return }
        let next = !st.enabled
        isBusyAction = true
        defer { isBusyAction = false }
        do {
            let res: ConfigActionResponse = try await request(
                path: "/api/config",
                method: "PUT",
                body: ["enabled": next, "runImmediatePoll": next]
            )
            if res.ok {
                await refreshStatus(forceHydrate: true)
                showToast(next ? "Flight monitoring resumed." : "Flight monitoring paused.")
            }
        } catch {
            showToast("Toggle failed: \(error.localizedDescription)")
        }
    }

    public func resetConfig() async {
        isBusyAction = true
        defer { isBusyAction = false }
        do {
            let res: ConfigActionResponse = try await request(path: "/api/config/reset", method: "POST", body: [:])
            if res.ok {
                formHydrated = false
                await refreshStatus(forceHydrate: true)
                showToast("Service reset to unconfigured state.")
            }
        } catch {
            showToast("Reset failed: \(error.localizedDescription)")
        }
    }

    public func pollNow(notify: Bool) async {
        isBusyAction = true
        defer { isBusyAction = false }
        do {
            let res: PollActionResponse = try await request(
                path: "/api/poll",
                method: "POST",
                body: ["notify": notify, "force": true],
                timeout: 18
            )
            if res.skipped == true && res.reason == "unconfigured" {
                showToast("Configure your street address and speaker in Setup first.")
                return
            }
            if let st = res.status {
                status = st
            } else {
                await refreshStatus(forceHydrate: false)
            }
            let count = status?.flights.count ?? 0
            let aud = res.audibleCount ?? status?.audibleCount ?? 0
            showToast(notify ? "Checked sky: \(aud) audible, \(count) on radar." : "Radar refreshed: \(count) aircraft nearby.")
        } catch {
            showToast("Poll failed: \(error.localizedDescription)")
        }
    }

    public func scanSpeakers() async {
        isBusyAction = true
        defer { isBusyAction = false }
        do {
            let res: SpeakerScanResponse = try await request(path: "/api/speakers/scan", method: "POST", body: [:])
            if let list = res.speakers {
                speakers = list
                showToast("Found \(list.count) smart speaker(s).")
            } else {
                showToast(res.error ?? "Speaker scan failed.")
            }
        } catch {
            showToast("Scan error: \(error.localizedDescription)")
        }
    }

    public func sendSpeakerAnnouncement(target: String? = nil, message: String? = nil, isEmergency: Bool = false) async {
        let tgt = target ?? (selectedSpeakerTarget.isEmpty ? (status?.config.speaker.target ?? "") : selectedSpeakerTarget)
        guard !tgt.isEmpty else {
            showToast("Select a Smart Speaker first.")
            return
        }
        isBusyAction = true
        defer { isBusyAction = false }
        var body: [String: Any] = [
            "target": tgt,
            "voice": selectedVoice,
            "engine": selectedVoice.hasPrefix("en_US-") ? "piper" : "kokoro",
            "prependChime": isEmergency ? true : prependChime,
            "isEmergency": isEmergency,
            "volume": overrideVolumeEnabled ? Int(overrideVolumePercent.rounded()) : NSNull(),
        ]
        if let message, !message.isEmpty {
            body["message"] = message
        }
        do {
            let res: SpeakerTestResponse = try await request(
                path: "/api/speakers/test",
                method: "POST",
                body: body,
                timeout: 25
            )
            showToast(res.ok ? "Announcement sent to speaker!" : (res.error ?? "Speaker failed."))
        } catch {
            showToast("Speaker error: \(error.localizedDescription)")
        }
    }

    public func clearHistory(resetCooldowns: Bool) async {
        isBusyAction = true
        defer { isBusyAction = false }
        do {
            let _: ConfigActionResponse = try await request(
                path: "/api/history/clear",
                method: "POST",
                body: ["resetCooldowns": resetCooldowns]
            )
            await refreshStatus(forceHydrate: false)
            showToast(resetCooldowns ? "History cleared & cooldowns reset." : "Alert history cleared.")
        } catch {
            showToast("Clear failed: \(error.localizedDescription)")
        }
    }

    public func enrichFlight(_ flight: NearbyFlight) async -> EnrichFlightResponse? {
        var body: [String: Any] = [
            "hex": flight.hex,
            "callsign": flight.callsign,
        ]
        if let lat = flight.lat { body["lat"] = lat }
        if let lon = flight.lon { body["lon"] = lon }
        return try? await request(path: "/api/flight/enrich", method: "POST", body: body, timeout: 10)
    }
}
#endif
