import Foundation
import RobOSFlightCore

#if canImport(SwiftUI)
import SwiftUI

private struct SelectedFlightModal: Identifiable {
    let id = UUID()
    let flight: NearbyFlight
    let historyEntry: NotificationHistoryEntry?
}

struct ContentView: View {
    @ObservedObject var store: FlightStore
    @State private var selectedTab: Int = 0
    @State private var serverInput: String = ""
    @State private var selectedModal: SelectedFlightModal?
    @State private var hasAutoSelectedTab: Bool = false

    private let bgPrimary = Color(red: 0.05, green: 0.07, blue: 0.09)
    private let bgCard = Color(red: 0.09, green: 0.11, blue: 0.14)

    private var trailingToolbarPlacement: ToolbarItemPlacement {
        #if os(iOS)
        return .topBarTrailing
        #else
        return .automatic
        #endif
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                radarTab
                    .tabItem {
                        Label("Live Radar", systemImage: "dot.radiowaves.left.and.right")
                    }
                    .tag(0)

                historyTab
                    .tabItem {
                        Label("Alert History", systemImage: "clock.arrow.circlepath")
                    }
                    .badge(store.status?.history.count ?? 0)
                    .tag(1)

                setupTab
                    .tabItem {
                        Label("Setup & Settings", systemImage: "slider.horizontal.3")
                    }
                    .tag(2)
            }
            .tint(.cyan)

            if let toast = store.toastMessage {
                Text(toast)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color(red: 0.07, green: 0.14, blue: 0.20))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.cyan, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .shadow(radius: 10)
                    .padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            serverInput = store.serverURL
            store.startAutoRefresh()
        }
        .onDisappear {
            store.stopAutoRefresh()
        }
        .onChange(of: store.status?.configured) { _, configured in
            guard let configured, !hasAutoSelectedTab else { return }
            hasAutoSelectedTab = true
            selectedTab = configured ? 0 : 2
        }
        .sheet(item: $selectedModal) { item in
            FlightDetailSheet(store: store, flight: item.flight, historyEntry: item.historyEntry)
        }
    }

    // MARK: - Status Pill & Header

    private var stateBadge: some View {
        let state = store.connectionError != nil ? "offline" : (store.status?.state ?? "connecting")
        let color: Color = {
            switch state {
            case "monitoring": return .green
            case "unconfigured": return .yellow
            case "paused", "quiet_hours": return .cyan
            case "offline": return .red
            default: return .gray
            }
        }()
        return Text(state.replacingOccurrences(of: "_", with: " ").uppercased())
            .font(.caption2.bold())
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.16))
            .overlay(Capsule().stroke(color.opacity(0.45), lineWidth: 1))
            .clipShape(Capsule())
    }

    // MARK: - Tab 1: Live Sky & Radar

    private var radarTab: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    let activeEmergencies = (store.status?.flights ?? []).filter { $0.isEmergency == true }
                    if !activeEmergencies.isEmpty {
                        let summary = activeEmergencies.map { "\($0.callsign) (\($0.emergencyLabel ?? $0.squawk ?? "EMERGENCY"))" }.joined(separator: ", ")
                        bannerView("EMERGENCY FLIGHT DETECTED: \(summary)", color: .red)
                    } else if let err = store.connectionError {
                        bannerView(err, color: .red)
                    } else if store.status?.configured == false {
                        bannerView(
                            "Setup Required: Enter your street address and Smart Speaker in Setup & Settings to start monitoring overhead flights.",
                            color: .yellow
                        )
                    }

                    // KPI Strip
                    let callsToday = store.status?.apiUsage?.totalCallsToday ?? store.status?.totalPolls ?? 0
                    let rateTag = store.status?.currentPollIntervalSeconds.map { "\($0)s" } ?? "auto"
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        kpiCard("Audible Now", "\(store.status?.audibleCount ?? 0)", color: .green)
                        kpiCard("On Radar", "\(store.status?.radarCount ?? 0)", color: .cyan)
                        kpiCard("API Calls Today", "\(callsToday) (\(rateTag))", color: .cyan)
                        kpiCard("Source", store.status?.lastProvider ?? (store.status?.configured == true ? "Waiting" : "Idle"), color: .secondary)
                    }

                    // Radar + Nearby Flights
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 14) {
                            radarCard.frame(maxWidth: 440)
                            nearbyFlightsCard.frame(maxWidth: .infinity)
                        }
                        VStack(spacing: 14) {
                            radarCard
                            nearbyFlightsCard
                        }
                    }
                }
                .padding()
            }
            .background(bgPrimary)
            .navigationTitle("Nearby Flight Notifier")
            .toolbar {
                ToolbarItemGroup(placement: trailingToolbarPlacement) {
                    stateBadge
                    if store.status?.configured == true {
                        Button(store.status?.enabled == true ? "Pause" : "Resume") {
                            Task { await store.toggleEnabled() }
                        }
                        .disabled(store.isBusyAction)
                    }
                    Button {
                        Task { await store.refreshStatus(forceHydrate: false) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
    }

    private var radarCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Overhead Radar")
                        .font(.headline)
                    if let loc = store.status?.config.location, !loc.streetAddress.isEmpty {
                        Text(loc.streetAddress)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("My Location not configured")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Scan") {
                    Task { await store.pollNow(notify: false) }
                }
                .buttonStyle(.bordered)
                .disabled(store.isBusyAction)

                Button("Check & Alert") {
                    Task { await store.pollNow(notify: true) }
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
                .disabled(store.isBusyAction)
            }

            RadarCanvasView(
                flights: store.status?.flights ?? [],
                maxDistanceMiles: store.status?.config.detection.maxDistanceMiles ?? 3.0,
                radarRadiusMiles: store.status?.config.detection.radarRadiusMiles ?? 15.0
            )
            .frame(maxWidth: 380)
            .frame(maxWidth: .infinity)

            HStack(spacing: 12) {
                legendDot(.green, "Audible")
                legendDot(.yellow, "Announced")
                legendDot(.cyan, "Nearby")
                Spacer()
                let maxDist = store.status?.config.detection.maxDistanceMiles ?? 3.0
                let maxAlt = store.status?.config.detection.maxAltitudeFeet ?? 12000
                Text(String(format: "%.1f mi / %d ft", maxDist, maxAlt))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(bgCard)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var nearbyFlightsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nearby Flights")
                        .font(.headline)
                    Text("Tap any flight for full route, photo & telemetry")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            let flights = store.status?.flights ?? []
            if store.status?.configured == false {
                Text("Configure your address and Smart Speaker in Setup & Settings to monitor overhead flights.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 24)
            } else if flights.isEmpty {
                Text("No aircraft detected within radar range right now.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 24)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(flights) { flight in
                        Button {
                            selectedModal = SelectedFlightModal(flight: flight, historyEntry: nil)
                        } label: {
                            flightRowView(flight)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background(bgCard)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func flightRowView(_ flight: NearbyFlight) -> some View {
        let isEm = flight.isEmergency == true
        let isAudible = flight.audible == true
        let routeStr = FlightFormatting.routeSummary(for: flight.route)
        let badgeFg: Color = isEm ? .red : (isAudible ? .green : .gray)
        let badgeBg: Color = badgeFg.opacity(0.2)
        let rowBg: Color = isEm ? Color.red.opacity(0.16) : (isAudible ? Color.green.opacity(0.09) : Color.black.opacity(0.28))
        let rowBorder: Color = isEm ? Color.red.opacity(0.85) : (isAudible ? Color.green.opacity(0.5) : Color.white.opacity(0.08))
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(FlightFormatting.displayTitle(for: flight))
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                Spacer()
                Text(FlightFormatting.reasonLabel(for: flight))
                    .font(.caption2.bold())
                    .foregroundStyle(badgeFg)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(badgeBg)
                    .clipShape(Capsule())
            }

            if !routeStr.isEmpty {
                Text(routeStr)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.cyan)
            }

            HStack(spacing: 12) {
                Text(String(format: "%.2f mi %@", flight.distanceMiles, flight.compassShort ?? ""))
                Text("Alt: \(flight.altitudeFeet.map { "\($0) ft" } ?? "—")")
                if let gs = flight.groundSpeedKnots {
                    Text("\(gs) kt")
                }
                if let model = flight.aircraftModel, !model.isEmpty {
                    Text(model)
                } else if let tc = flight.typeCode, !tc.isEmpty {
                    Text(tc)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.cyan)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(rowBg)
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(rowBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }

    // MARK: - Tab 2: Alert History

    private var historyTab: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    let entries = store.status?.history ?? []
                    if entries.isEmpty {
                        Text("No overhead flight announcements sent yet.")
                            .foregroundStyle(.secondary)
                            .padding(.top, 40)
                            .frame(maxWidth: .infinity)
                    } else {
                        ForEach(entries) { entry in
                            Button {
                                selectedModal = SelectedFlightModal(flight: entry.toNearbyFlight(), historyEntry: entry)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text("\(entry.airlineName ?? entry.callsign) · \(entry.callsign)")
                                            .font(.subheadline.bold())
                                            .foregroundStyle(.white)
                                        Spacer()
                                        Text(entry.ok ? "Spoken: \(entry.targetSpeakerName ?? entry.targetSpeaker ?? "Speaker")" : "Failed")
                                            .font(.caption2.bold())
                                            .foregroundStyle(entry.ok ? .green : .red)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background((entry.ok ? Color.green : Color.red).opacity(0.18))
                                            .clipShape(Capsule())
                                    }

                                    let routeStr = FlightFormatting.routeSummary(for: entry.route)
                                    if !routeStr.isEmpty {
                                        Text(routeStr)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.cyan)
                                    }

                                    HStack(spacing: 12) {
                                        Text(String(format: "%.2f mi %@", entry.distanceMiles, entry.compassShort ?? ""))
                                        if let alt = entry.altitudeFeet {
                                            Text("\(alt) ft")
                                        }
                                        if let model = entry.aircraftModel, !model.isEmpty {
                                            Text(model)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption2)
                                            .foregroundStyle(.cyan)
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                    Text("“\(entry.message)”")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.88))
                                        .padding(8)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color.black.opacity(0.32))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .padding(12)
                                .background(bgCard)
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding()
            }
            .background(bgPrimary)
            .navigationTitle("Alert History")
            .toolbar {
                ToolbarItemGroup(placement: trailingToolbarPlacement) {
                    Button("Clear") {
                        Task { await store.clearHistory(resetCooldowns: false) }
                    }
                    Button("Reset Cooldowns") {
                        Task { await store.clearHistory(resetCooldowns: true) }
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: Setup & Settings

    private var setupTab: some View {
        NavigationStack {
            Form {
                Section("RobOS Nearby Flight Service") {
                    HStack {
                        TextField("http://192.168.1.25:19240", text: $serverInput)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            #endif
                        Button("Connect") {
                            Task { await store.updateServerURL(serverInput) }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.cyan)
                    }
                    if let host = store.status?.hostname {
                        LabeledContent("Connected Host", value: "\(host) (\(store.status?.state ?? ""))")
                    }
                    if let err = store.connectionError {
                        Text(err).font(.caption).foregroundStyle(.red)
                    }
                }

                Section("1. My Location (Street Address)") {
                    HStack {
                        TextField("Enter your street address", text: $store.addressInput)
                        Button("Find Address") {
                            Task { await store.geocodeAddress() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.cyan)
                        .disabled(store.isBusyAction)
                    }

                    if !store.geocodeCandidates.isEmpty {
                        ForEach(store.geocodeCandidates) { cand in
                            Button {
                                store.selectCandidate(cand)
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(cand.displayName).font(.caption)
                                    Text(String(format: "%.5f, %.5f", cand.lat, cand.lon))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    if !store.latInput.isEmpty && !store.lonInput.isEmpty {
                        LabeledContent("Resolved Location", value: store.resolvedDisplayName.isEmpty ? store.addressInput : store.resolvedDisplayName)
                        LabeledContent("Coordinates", value: "\(store.latInput), \(store.lonInput)")
                    }
                }

                Section("2. Smart Speaker Notification") {
                    Picker("Target Smart Speaker", selection: $store.selectedSpeakerTarget) {
                        Text("-- Select Speaker --").tag("")
                        Text("All Home Smart Speakers").tag("all")
                        ForEach(store.speakers) { spk in
                            Text(spk.displayLabel).tag(spk.ip)
                        }
                    }

                    Picker("Voice", selection: $store.selectedVoice) {
                        Text("Heart (Warm Female)").tag("af_heart")
                        Text("Michael (Male)").tag("am_michael")
                        Text("Adam (Male)").tag("am_adam")
                        Text("Bella (Female)").tag("af_bella")
                        Text("Lessac (Fast Local Piper)").tag("en_US-lessac-medium")
                    }

                    Picker("Announcement Style", selection: $store.selectedStyle) {
                        Text("Detailed (Flight, Aircraft, From → To)").tag("detailed")
                        Text("Concise (Flight & Route)").tag("concise")
                    }

                    Toggle("Play Chime Before Announcement", isOn: $store.prependChime)

                    Toggle("Speaker Volume Override", isOn: $store.overrideVolumeEnabled)

                    if store.overrideVolumeEnabled {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Announcement Volume")
                                Spacer()
                                Text("\(Int(store.overrideVolumePercent.rounded()))%")
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(.cyan)
                            }
                            Slider(value: $store.overrideVolumePercent, in: 0...100, step: 5)
                                .tint(.cyan)
                        }
                    } else {
                        Text("Using speaker's current volume (emergencies still boost to 95%).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Button("Scan LAN Speakers") {
                            Task { await store.scanSpeakers() }
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.isBusyAction)

                        Spacer()

                        Button("Test Speaker") {
                            Task { await store.sendSpeakerAnnouncement() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.cyan)
                        .disabled(store.isBusyAction)
                    }
                }

                Section("3. Audibility & Polling Rules") {
                    Stepper(value: $store.maxDistanceMiles, in: 0.5...25.0, step: 0.5) {
                        LabeledContent("Max Distance", value: String(format: "%.1f miles", store.maxDistanceMiles))
                    }
                    Stepper(value: $store.maxAltitudeFeet, in: 1000...45000, step: 1000) {
                        LabeledContent("Max Altitude", value: "\(store.maxAltitudeFeet) ft")
                    }
                    Stepper(value: $store.minAltitudeFeet, in: 0...5000, step: 100) {
                        LabeledContent("Min Altitude", value: "\(store.minAltitudeFeet) ft")
                    }
                    Stepper(value: $store.pollIntervalSeconds, in: 15...300, step: 5) {
                        LabeledContent("Poll Interval", value: "\(store.pollIntervalSeconds) sec")
                    }
                    Stepper(value: $store.cooldownMinutes, in: 1...120, step: 1) {
                        LabeledContent("Repeat Cooldown", value: "\(store.cooldownMinutes) min")
                    }
                    Toggle("Smart Adaptive Polling (20s active / 60s idle)", isOn: $store.adaptivePolling)
                    Toggle("Commercial Airlines Only", isOn: $store.commercialOnly)
                    Toggle("Look Up Origin / Destination Routes", isOn: $store.lookupRoutes)
                    Toggle("Quiet Hours (\(store.quietStart)–\(store.quietEnd))", isOn: $store.quietHoursEnabled)
                    Toggle("Active Immediately After Save", isOn: $store.enableAfterSave)
                }

                Section {
                    Button {
                        Task {
                            let ok = await store.saveConfig()
                            if ok { selectedTab = 0 }
                        }
                    } label: {
                        Text("Save & Activate Service")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                    .disabled(store.isBusyAction)

                    Button("Reset to Unconfigured", role: .destructive) {
                        Task { await store.resetConfig() }
                    }
                    .disabled(store.isBusyAction)
                }
            }
            .navigationTitle("Setup & Settings")
            .toolbar {
                ToolbarItem(placement: trailingToolbarPlacement) {
                    stateBadge
                }
            }
        }
    }

    // MARK: - Helpers

    private func bannerView(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(color == .yellow ? Color.yellow : Color.red.opacity(0.95))
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.14))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(color.opacity(0.45), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func kpiCard(_ label: String, _ value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.bold())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bgCard)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}
#endif
