import Foundation
import RobOSAssistantCore

#if canImport(SwiftUI)
import SwiftUI

enum RobOSPalette {
    static let bgPrimary = Color(red: 13/255, green: 17/255, blue: 23/255)
    static let bgCard = Color(red: 22/255, green: 27/255, blue: 34/255)
    static let border = Color(red: 48/255, green: 54/255, blue: 61/255)
    static let accent = Color(red: 0/255, green: 188/255, blue: 212/255)
    static let success = Color(red: 34/255, green: 197/255, blue: 94/255)
    static let warning = Color(red: 234/255, green: 179/255, blue: 8/255)
    static let danger = Color(red: 239/255, green: 68/255, blue: 68/255)
    static let muted = Color(red: 139/255, green: 148/255, blue: 158/255)
}

func formatByteCount(_ bytes: Int64) -> String {
    if bytes < 1024 { return "\(bytes) B" }
    let kb = Double(bytes) / 1024.0
    if kb < 1024.0 { return String(format: "%.1f KB", kb) }
    return String(format: "%.1f MB", kb / 1024.0)
}

struct RobOSSectionCard<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 11, content: content)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RobOSPalette.bgCard, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(RobOSPalette.border, lineWidth: 1))
    }
}

struct RobOSStatusPill: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.16), in: Capsule())
            .overlay(Capsule().stroke(color.opacity(0.45), lineWidth: 1))
            .foregroundStyle(color)
    }
}

struct LiveWaveformBarsView: View {
    let bars: [Float]
    let active: Bool
    let speechDetected: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(0..<max(1, bars.count), id: \.self) { idx in
                let h = CGFloat(min(1.0, max(0.06, bars[idx])))
                RoundedRectangle(cornerRadius: 3)
                    .fill(!active ? RobOSPalette.border : (speechDetected ? RobOSPalette.success : RobOSPalette.accent))
                    .frame(maxWidth: .infinity)
                    .frame(height: 8 + h * 46)
            }
        }
        .frame(height: 58)
        .padding(.vertical, 4)
    }
}

struct EndpointCopyRowView: View {
    let label: String
    let url: String
    let onCopy: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption2).foregroundStyle(RobOSPalette.muted)
                Text(url).font(.caption.monospaced()).foregroundStyle(.white)
            }
            Spacer()
            Button("Copy", action: onCopy)
                .font(.caption.bold())
                .foregroundStyle(RobOSPalette.accent)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RobOSPalette.bgPrimary, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(RobOSPalette.border, lineWidth: 1))
    }
}

struct RecordingCardContentView: View {
    let item: AudioRecordingEntry
    let isPlaying: Bool
    let serverConnected: Bool
    let robosPeople: [String]
    let onPlay: () -> Void
    let onEnroll: (String) -> Void
    let onCopy: (() -> Void)?
    let onDelete: (() -> Void)?

    @State private var showingEnrollSheet = false
    @State private var speakerDraft = ""

    private var badgeColor: Color {
        switch item.actionStatus {
        case .ACTION_EXECUTED: return RobOSPalette.success
        case .SERVER_OFFLINE_RECORDED_ONLY, .UNAUTHORIZED_SPEAKER_BLOCKED: return RobOSPalette.warning
        case .ACTION_FAILED: return RobOSPalette.danger
        case .AMBIENT_RECORDED: return RobOSPalette.accent
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                RobOSStatusPill(text: item.actionStatus.label, color: badgeColor)
                if !item.speakerName.isEmpty {
                    let conf = item.speakerConfidencePct > 0 ? " · \(item.speakerConfidencePct)%" : ""
                    RobOSStatusPill(text: "🗣️ \(item.speakerName)\(conf)", color: RobOSPalette.success)
                }
                Spacer()
                Text(String(format: "%.1fs · %d dB", Double(item.durationMs) / 1000.0, Int(item.peakDbFs)))
                    .font(.caption.monospaced())
                    .foregroundStyle(RobOSPalette.muted)
            }

            Text(item.transcript)
                .font(.body.weight(.medium))
                .foregroundStyle(.white)

            if !item.assistantReply.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("RobOS Voice Reply")
                        .font(.caption2.bold())
                        .foregroundStyle(RobOSPalette.accent)
                    Text(item.assistantReply)
                        .font(.callout)
                        .foregroundStyle(.white)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RobOSPalette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(RobOSPalette.accent.opacity(0.35), lineWidth: 1))
            } else if !item.actionSummary.isEmpty {
                Text(item.actionSummary)
                    .font(.caption)
                    .foregroundStyle(RobOSPalette.muted)
            }

            Text("\(item.createdAtIso) · \(item.room) · \(formatByteCount(item.sizeBytes))")
                .font(.caption2)
                .foregroundStyle(RobOSPalette.muted)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button(action: onPlay) {
                        Text(isPlaying ? "⏹ Stop Audio" : "▶ Play WAV")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isPlaying ? RobOSPalette.danger : RobOSPalette.accent)

                    if serverConnected {
                        Button(item.speakerName.isEmpty ? "Enroll Voice" : "🗣️ \(item.speakerName)") {
                            speakerDraft = item.speakerName
                            showingEnrollSheet = true
                        }
                        .buttonStyle(.bordered)
                    }

                    if let onCopy = onCopy {
                        Button("Copy Text", action: onCopy)
                            .buttonStyle(.bordered)
                    }

                    if let onDelete = onDelete {
                        Button("Delete", role: .destructive, action: onDelete)
                            .buttonStyle(.bordered)
                    }
                }
            }
        }
        .sheet(isPresented: $showingEnrollSheet) {
            NavigationStack {
                Form {
                    Section("Train WeSpeaker CAM++ Voiceprint on RobOS Server") {
                        TextField("Speaker Name (e.g. Nick, Diana, Leo)", text: $speakerDraft)
                    }
                    if !robosPeople.isEmpty {
                        Section("Quick Pick RobOS User") {
                            ForEach(robosPeople, id: \.self) { person in
                                Button(person) {
                                    onEnroll(person)
                                    showingEnrollSheet = false
                                }
                            }
                        }
                    }
                }
                .navigationTitle("Enroll Voiceprint")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showingEnrollSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Enroll") {
                            let clean = speakerDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !clean.isEmpty {
                                onEnroll(clean)
                                showingEnrollSheet = false
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Full-Screen "Commander" Voice Commands Cheatsheet Page (Top-Left X Close Button)

struct CommanderCheatsheetPageView: View {
    let onClose: () -> Void
    let onSelectCommand: (String) -> Void

    @State private var filterText: String = ""
    @State private var selectedSectionId: String = ""

    private var filteredSections: [CommanderCommandSection] {
        CommanderCheatsheetCatalog.filter(
            query: filterText,
            sectionId: selectedSectionId.isEmpty ? nil : selectedSectionId
        )
    }

    private var visibleCommandCount: Int {
        filteredSections.reduce(0) { $0 + $1.items.count }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Header Bar with X Close Button on Top Left
            HStack(spacing: 14) {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(RobOSPalette.bgCard, in: Circle())
                        .overlay(Circle().stroke(RobOSPalette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close Commands Cheatsheet")

                VStack(alignment: .leading, spacing: 2) {
                    Text("RobOS \"Commander\" Voice Commands")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Complete Reference · \(visibleCommandCount) of \(CommanderCheatsheetCatalog.totalCommandCount) commands across \(CommanderCheatsheetCatalog.sections.count) categories")
                        .font(.caption)
                        .foregroundStyle(RobOSPalette.muted)
                }

                Spacer()

                RobOSStatusPill(
                    text: "\(visibleCommandCount) Commands",
                    color: RobOSPalette.accent
                )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(RobOSPalette.bgCard)
            .overlay(alignment: .bottom) {
                Rectangle().fill(RobOSPalette.border).frame(height: 1)
            }

            // Search + Category Filter Strip
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(RobOSPalette.muted)
                    TextField("Search 775 Commander voice commands (e.g. grocery, music, roku, calendar, kgraph)…", text: $filterText)
                        .textFieldStyle(.plain)
                        .foregroundStyle(.white)
                    if !filterText.isEmpty {
                        Button {
                            filterText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(RobOSPalette.muted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(RobOSPalette.bgCard, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(RobOSPalette.border, lineWidth: 1))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button("All (\(CommanderCheatsheetCatalog.totalCommandCount))") {
                            selectedSectionId = ""
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .tint(selectedSectionId.isEmpty ? RobOSPalette.accent : RobOSPalette.bgCard)

                        ForEach(CommanderCheatsheetCatalog.sections) { sec in
                            Button("\(sec.title) (\(sec.items.count))") {
                                selectedSectionId = (selectedSectionId == sec.id) ? "" : sec.id
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.borderedProminent)
                            .tint(selectedSectionId == sec.id ? RobOSPalette.accent : RobOSPalette.bgCard)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(RobOSPalette.bgPrimary)

            // Main Scrollable Cheatsheet Body
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if filterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && selectedSectionId.isEmpty {
                        RobOSSectionCard {
                            Text("How to Speak Them")
                                .font(.subheadline.bold())
                                .foregroundStyle(RobOSPalette.accent)
                            ForEach(0..<CommanderCheatsheetCatalog.howToSpeakLines.count, id: \.self) { idx in
                                let row = CommanderCheatsheetCatalog.howToSpeakLines[idx]
                                HStack(alignment: .top, spacing: 8) {
                                    Text("\(row.label):")
                                        .font(.caption.bold())
                                        .foregroundStyle(.white)
                                        .frame(width: 148, alignment: .leading)
                                    Text(row.detail)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(RobOSPalette.muted)
                                }
                            }
                            Text("Tip: Tap any command below to load it into the Ask RobOS Assistant prompt box.")
                                .font(.caption2)
                                .foregroundStyle(RobOSPalette.muted)
                        }
                    }

                    if filteredSections.isEmpty {
                        RobOSSectionCard {
                            Text("No voice commands match \"\(filterText)\".")
                                .foregroundStyle(RobOSPalette.muted)
                        }
                    } else {
                        let columns = [GridItem(.adaptive(minimum: 310), spacing: 10)]
                        ForEach(filteredSections) { sec in
                            RobOSSectionCard {
                                HStack {
                                    Text(sec.title)
                                        .font(.headline)
                                        .foregroundStyle(RobOSPalette.accent)
                                    Spacer()
                                    Text("\(sec.items.count)")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(RobOSPalette.muted)
                                }

                                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                                    ForEach(sec.items) { cmd in
                                        Button {
                                            onSelectCommand(cmd.phrase)
                                        } label: {
                                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                                Text(String(format: "%3d.", cmd.number))
                                                    .font(.caption.monospaced())
                                                    .foregroundStyle(RobOSPalette.muted)
                                                Text("Commander, ")
                                                    .font(.caption.monospaced())
                                                    .foregroundStyle(RobOSPalette.accent.opacity(0.85))
                                                + Text(cmd.phrase)
                                                    .font(.callout.monospaced())
                                                    .foregroundStyle(.white)
                                                Spacer(minLength: 0)
                                            }
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 7)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(RobOSPalette.bgPrimary, in: RoundedRectangle(cornerRadius: 8))
                                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(RobOSPalette.border, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(RobOSPalette.bgPrimary)
        }
        .background(RobOSPalette.bgPrimary.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

// MARK: - Root 4-Tab + OLED Blackout Container

public struct RobOSAssistantRootView: View {
    @ObservedObject var coordinator: AssistantCoordinator
    @State private var selectedTab: Int = 0
    @State private var askDraft: String = ""
    @State private var toastText: String = ""
    @State private var showingCommandsCheatsheet: Bool = false

    public init(coordinator: AssistantCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        ZStack {
            if coordinator.oledBlackoutActive {
                oledBlackoutOverlay
            } else {
                TabView(selection: $selectedTab) {
                    NavigationStack {
                        listenTab
                            .navigationTitle(coordinator.config.assistantName)
                            .toolbar { topToolbarItems }
                    }
                    .tabItem { Label("Listen", systemImage: "waveform.and.mic") }
                    .tag(0)

                    NavigationStack {
                        recordingsTab
                            .navigationTitle("Recordings (\(coordinator.status.totalRecordings))")
                            .toolbar { topToolbarItems }
                    }
                    .tabItem { Label("Recordings", systemImage: "recordingtape") }
                    .tag(1)

                    NavigationStack {
                        assistantTab
                            .navigationTitle("Assistant Settings")
                            .toolbar { topToolbarItems }
                    }
                    .tabItem { Label("Assistant", systemImage: "person.wave.2.fill") }
                    .tag(2)

                    NavigationStack {
                        serverTab
                            .navigationTitle("RobOS Server & LAN")
                            .toolbar { topToolbarItems }
                    }
                    .tabItem { Label("Server", systemImage: "server.rack") }
                    .tag(3)
                }
                .tint(RobOSPalette.accent)
            }
        }
        .preferredColorScheme(.dark)
        #if os(iOS)
        .fullScreenCover(isPresented: $showingCommandsCheatsheet) {
            CommanderCheatsheetPageView(
                onClose: { showingCommandsCheatsheet = false },
                onSelectCommand: { phrase in
                    askDraft = phrase
                    selectedTab = 0
                    showingCommandsCheatsheet = false
                }
            )
        }
        #else
        .sheet(isPresented: $showingCommandsCheatsheet) {
            CommanderCheatsheetPageView(
                onClose: { showingCommandsCheatsheet = false },
                onSelectCommand: { phrase in
                    askDraft = phrase
                    selectedTab = 0
                    showingCommandsCheatsheet = false
                }
            )
        }
        #endif
    }

    @ToolbarContentBuilder
    private var topToolbarItems: some ToolbarContent {
        ToolbarItem(placement: .automatic) {
            Button {
                showingCommandsCheatsheet = true
            } label: {
                Label("Commands", systemImage: "list.bullet.rectangle")
            }
        }
        ToolbarItem(placement: .automatic) {
            Button {
                coordinator.oledBlackoutActive = true
                DeviceTelemetryInspector.setKeepScreenAwake(true)
            } label: {
                Label("OLED Blackout", systemImage: "moon.fill")
            }
        }
    }

    private var oledBlackoutOverlay: some View {
        ZStack(alignment: .bottomLeading) {
            Color.black.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 4) {
                Text("● \(coordinator.config.assistantName) · \(coordinator.status.listeningState.label)")
                    .font(.footnote)
                    .foregroundStyle(Color(white: 0.22))
                Text(coordinator.status.actionsArmed
                     ? "RobOS Server Connected · Double-tap screen to wake"
                     : "Recorder Only (Audio + Text) · Double-tap screen to wake")
                    .font(.caption2)
                    .foregroundStyle(Color(white: 0.17))
            }
            .padding(24)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            coordinator.oledBlackoutActive = false
            DeviceTelemetryInspector.setKeepScreenAwake(coordinator.config.keepScreenAwake)
        }
    }

    // MARK: - Tab 1: Listen

    private var listenTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                let serverConnected = coordinator.status.actionsArmed

                // 1. RobOS Server Connection Gate Banner
                RobOSSectionCard {
                    HStack {
                        RobOSStatusPill(
                            text: serverConnected ? "RobOS Server Connected" : "Recorder Mode Only",
                            color: serverConnected ? RobOSPalette.success : RobOSPalette.warning
                        )
                        Spacer()
                        if serverConnected && coordinator.status.serverLatencyMs > 0 {
                            Text("\(coordinator.status.serverLatencyMs) ms")
                                .font(.caption.monospaced())
                                .foregroundStyle(RobOSPalette.muted)
                        }
                    }
                    if serverConnected {
                        let hostDisplay = coordinator.status.serverHostname.isEmpty ? coordinator.status.serverHost : coordinator.status.serverHostname
                        Text("Connected to \(hostDisplay) (\(coordinator.status.serverHost):\(coordinator.status.serverPort)). Server Whisper transcribes speech and wake word \"Commander\" executes RobOS actions.")
                            .font(.subheadline)
                            .foregroundStyle(.white)
                    } else {
                        Text("No RobOS Server connected. Listening 24/7 and recording all speech as audio (.wav) + offline text like a surveillance camera. Connect a RobOS Server (:19188) to execute actions.")
                            .font(.subheadline)
                            .foregroundStyle(RobOSPalette.muted)
                        HStack(spacing: 10) {
                            Button("Find RobOS Server") {
                                coordinator.discoverServerOnWifi()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(RobOSPalette.accent)

                            Button("Server Settings") {
                                selectedTab = 3
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                // 2. Live 24/7 Microphone Surveillance & 16-Bar Waveform Card
                RobOSSectionCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            RobOSStatusPill(
                                text: coordinator.status.listeningState.label,
                                color: coordinator.status.listeningState == .RECORDING_SPEECH ? RobOSPalette.success : RobOSPalette.accent
                            )
                            Text("\(coordinator.config.room) · \(Int(coordinator.status.rmsDbFs)) dBFS (Noise floor \(Int(coordinator.status.noiseFloorDbFs)) dBFS)")
                                .font(.caption.monospaced())
                                .foregroundStyle(RobOSPalette.muted)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { coordinator.config.enabled },
                            set: { v in coordinator.updateConfig { $0.enabled = v } }
                        ))
                        .labelsHidden()
                        .tint(RobOSPalette.accent)
                    }

                    if coordinator.status.listeningState == .PERMISSION_NEEDED {
                        Button("Grant Microphone & Offline Speech Permissions") {
                            coordinator.requestPermissionsAndStart()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(RobOSPalette.danger)
                    }

                    if !coordinator.status.errorMessage.isEmpty {
                        Text(coordinator.status.errorMessage)
                            .font(.caption)
                            .foregroundStyle(RobOSPalette.danger)
                    }

                    if !coordinator.status.offlineSttStatusDetail.isEmpty {
                        Text(coordinator.status.offlineSttStatusDetail)
                            .font(.caption2)
                            .foregroundStyle(RobOSPalette.muted)
                    }

                    LiveWaveformBarsView(
                        bars: coordinator.status.waveformBars,
                        active: coordinator.status.running,
                        speechDetected: coordinator.status.vadSpeechActive
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        if !coordinator.status.livePartialTranscript.isEmpty {
                            Text("● Live Speech")
                                .font(.caption2.bold())
                                .foregroundStyle(RobOSPalette.success)
                            Text(coordinator.status.livePartialTranscript)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.white)
                        } else {
                            Text(serverConnected
                                 ? "Say \"Commander…\" to run an action (audio processed by RobOS Server Whisper), or speak normally to record audio + text."
                                 : "Listening continuously. Spoken words are transcribed offline on-device and saved with .wav audio.")
                                .font(.footnote)
                                .foregroundStyle(RobOSPalette.muted)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RobOSPalette.bgPrimary, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(RobOSPalette.border, lineWidth: 1))
                }

                // 3. Direct Ask RobOS Assistant Prompt Box
                RobOSSectionCard {
                    HStack {
                        Text("Ask RobOS Assistant")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Spacer()
                        Button {
                            showingCommandsCheatsheet = true
                        } label: {
                            Label("Commands Cheatsheet (\(CommanderCheatsheetCatalog.totalCommandCount))", systemImage: "list.bullet.rectangle")
                                .font(.caption.bold())
                        }
                        .buttonStyle(.bordered)
                        .tint(RobOSPalette.accent)
                    }
                    Text(serverConnected
                         ? "Send a command directly to your connected RobOS Voice Server and speak the reply."
                         : "Disabled while RobOS Server is disconnected (actions require an active RobOS Server).")
                        .font(.caption)
                        .foregroundStyle(RobOSPalette.muted)

                    HStack(spacing: 10) {
                        TextField("Ask anything or enter a command…", text: $askDraft)
                            .textFieldStyle(.roundedBorder)
                            .disabled(!serverConnected)
                        Button(serverConnected ? "Send" : "Server Offline") {
                            let q = askDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !q.isEmpty {
                                coordinator.sendDirectCommand(q)
                                askDraft = ""
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(RobOSPalette.accent)
                        .disabled(!serverConnected || askDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                // 4. Latest Recorded Utterance
                if let latest = coordinator.recordings.first {
                    RobOSSectionCard {
                        HStack {
                            Text("Latest Recorded Utterance").font(.headline).foregroundStyle(.white)
                            Spacer()
                            Button("All (\(coordinator.status.totalRecordings)) →") {
                                selectedTab = 1
                            }
                            .font(.caption.bold())
                            .foregroundStyle(RobOSPalette.accent)
                        }
                        RecordingCardContentView(
                            item: latest,
                            isPlaying: coordinator.status.activePlaybackId == latest.id,
                            serverConnected: serverConnected,
                            robosPeople: coordinator.status.robosPeople,
                            onPlay: { coordinator.togglePlayRecording(latest.id) },
                            onEnroll: { name in coordinator.enrollSpeaker(recordingId: latest.id, speakerName: name) },
                            onCopy: { DeviceTelemetryInspector.copyToClipboard(latest.transcript) },
                            onDelete: nil
                        )
                    }
                }

                // 5. 24/7 Surveillance Telemetry & LAN Stream
                RobOSSectionCard {
                    Text("24/7 Surveillance Telemetry & LAN Stream")
                        .font(.headline)
                        .foregroundStyle(.white)
                    let batt = coordinator.status.batteryPercent >= 0
                        ? "\(coordinator.status.batteryPercent)% (\(coordinator.status.charging ? "Charging" : "On Battery"))"
                        : "Power nominal"
                    Text("\(batt) · \(coordinator.status.totalRecordings) clips (\(formatByteCount(coordinator.status.totalStorageBytes)))")
                        .font(.caption)
                        .foregroundStyle(RobOSPalette.muted)

                    if let webUrl = coordinator.status.baseUrl {
                        EndpointCopyRowView(label: "Web Console", url: webUrl) {
                            DeviceTelemetryInspector.copyToClipboard(webUrl)
                        }
                    }
                    if let wavUrl = coordinator.status.audioStreamUrl {
                        EndpointCopyRowView(label: "Live Audio (.wav)", url: wavUrl) {
                            DeviceTelemetryInspector.copyToClipboard(wavUrl)
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(RobOSPalette.bgPrimary)
    }

    // MARK: - Tab 2: Recordings

    private var recordingsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(coordinator.status.totalRecordings) clips · \(formatByteCount(coordinator.status.totalStorageBytes)) / \(coordinator.config.retentionMaxMb) MB")
                    .font(.caption)
                    .foregroundStyle(RobOSPalette.muted)
                Spacer()
                if coordinator.status.totalRecordings > 0 {
                    Button("Clear All", role: .destructive) {
                        coordinator.archiveStore.clearAll()
                        coordinator.refreshArchive()
                    }
                    .font(.caption.bold())
                }
            }

            TextField("Search speaker name, transcripts, replies, or room…", text: $coordinator.searchQuery)
                .textFieldStyle(.roundedBorder)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RecordingFilter.allCases) { flt in
                        Button(flt.label) {
                            coordinator.selectedFilter = flt
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(coordinator.selectedFilter == flt ? RobOSPalette.accent : RobOSPalette.bgCard)
                    }
                }
            }

            let items = coordinator.filteredRecordings
            if items.isEmpty {
                Spacer()
                HStack {
                    Spacer()
                    Text("No audio recordings match this filter yet.")
                        .foregroundStyle(RobOSPalette.muted)
                    Spacer()
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(items) { item in
                            RobOSSectionCard {
                                RecordingCardContentView(
                                    item: item,
                                    isPlaying: coordinator.status.activePlaybackId == item.id,
                                    serverConnected: coordinator.status.actionsArmed,
                                    robosPeople: coordinator.status.robosPeople,
                                    onPlay: { coordinator.togglePlayRecording(item.id) },
                                    onEnroll: { name in coordinator.enrollSpeaker(recordingId: item.id, speakerName: name) },
                                    onCopy: { DeviceTelemetryInspector.copyToClipboard(item.transcript) },
                                    onDelete: {
                                        coordinator.archiveStore.delete(id: item.id)
                                        coordinator.refreshArchive()
                                    }
                                )
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(RobOSPalette.bgPrimary)
    }

    // MARK: - Tab 3: Assistant Settings

    private var assistantTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                RobOSSectionCard {
                    Text("Identity & Smart Home Room").font(.headline).foregroundStyle(.white)
                    TextField("Assistant Name", text: Binding(
                        get: { coordinator.config.assistantName },
                        set: { v in coordinator.updateConfig { $0.assistantName = v } }
                    ))
                    .textFieldStyle(.roundedBorder)

                    Picker("Smart Home Room", selection: Binding(
                        get: { coordinator.config.room },
                        set: { r in coordinator.updateConfig { $0.room = r } }
                    )) {
                        ForEach(Array(Set(DEFAULT_ROOMS + [coordinator.config.room])).sorted(), id: \.self) { r in
                            Text(r).tag(r)
                        }
                    }
                }

                RobOSSectionCard {
                    Text("Wake Word & Voice Replies").font(.headline).foregroundStyle(.white)
                    Toggle(isOn: Binding(
                        get: { coordinator.config.wakeWordEnabled },
                        set: { v in coordinator.updateConfig { $0.wakeWordEnabled = v } }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Wake Phrase (\"Commander, <command>\")")
                            Text("Say \"Commander\" + your command together in one phrase.")
                                .font(.caption).foregroundStyle(RobOSPalette.muted)
                        }
                    }
                    .tint(RobOSPalette.accent)

                    Toggle(isOn: Binding(
                        get: { coordinator.config.speakServerReplies },
                        set: { v in coordinator.updateConfig { $0.speakServerReplies = v } }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Speak RobOS Replies Out Loud")
                            Text("Plays natural Kokoro / Edge-TTS replies from the RobOS Server with echo suppression.")
                                .font(.caption).foregroundStyle(RobOSPalette.muted)
                        }
                    }
                    .tint(RobOSPalette.accent)
                }

                RobOSSectionCard {
                    Text("Voiceprint Speaker Identification").font(.headline).foregroundStyle(.white)
                    let count = coordinator.status.enrolledSpeakers.count
                    RobOSStatusPill(
                        text: count > 0 ? "🗣️ \(count) Voice\(count == 1 ? "" : "s") Enrolled" : "No Voices Enrolled Yet",
                        color: count > 0 ? RobOSPalette.success : RobOSPalette.accent
                    )
                    if count > 0 {
                        Text("Known voices: \(coordinator.status.enrolledSpeakers.joined(separator: ", "))")
                            .font(.caption)
                    }
                    Toggle(isOn: Binding(
                        get: { coordinator.config.requireAuthorizedSpeaker },
                        set: { v in coordinator.updateConfig { $0.requireAuthorizedSpeaker = v } }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Authorized Users Only (Default)")
                            Text("Only execute \"Commander\" commands spoken by an authorized RobOS User voiceprint.")
                                .font(.caption).foregroundStyle(RobOSPalette.muted)
                        }
                    }
                    .tint(RobOSPalette.accent)
                }

                RobOSSectionCard {
                    Text("Surveillance Recording & Retention").font(.headline).foregroundStyle(.white)
                    Toggle("Record All Detected Speech", isOn: Binding(
                        get: { coordinator.config.recordAllSpeech },
                        set: { v in coordinator.updateConfig { $0.recordAllSpeech = v } }
                    ))
                    .tint(RobOSPalette.accent)

                    Toggle("Also Save Non-Speech Sounds", isOn: Binding(
                        get: { coordinator.config.saveNonSpeechNoise },
                        set: { v in coordinator.updateConfig { $0.saveNonSpeechNoise = v } }
                    ))
                    .tint(RobOSPalette.accent)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("VAD Microphone Sensitivity: \(coordinator.config.vadSensitivity)%")
                        Slider(
                            value: Binding(
                                get: { Double(coordinator.config.vadSensitivity) },
                                set: { v in coordinator.updateConfig { $0.vadSensitivity = Int(v.rounded()) } }
                            ),
                            in: 10...95,
                            step: 1
                        )
                        .tint(RobOSPalette.accent)
                    }

                    Picker("End-of-Speech Silence Hang Time", selection: Binding(
                        get: { coordinator.config.silenceHangMs },
                        set: { ms in coordinator.updateConfig { $0.silenceHangMs = ms } }
                    )) {
                        Text("0.5s (Fast)").tag(500)
                        Text("0.7s (Snappy)").tag(700)
                        Text("1.05s (Balanced — Default)").tag(1050)
                        Text("1.8s (Long pauses)").tag(1800)
                        Text("2.5s (Dictation)").tag(2500)
                    }

                    Picker("Automatic Storage Retention Cap", selection: Binding(
                        get: { coordinator.config.retentionMaxMb },
                        set: { mb in coordinator.updateConfig { $0.retentionMaxMb = mb } }
                    )) {
                        Text("128 MB (~2 hours)").tag(128)
                        Text("512 MB (~9 hours)").tag(512)
                        Text("1 GB (~18 hours)").tag(1024)
                        Text("2 GB (~36 hours)").tag(2048)
                    }
                }
            }
            .padding(16)
        }
        .background(RobOSPalette.bgPrimary)
    }

    // MARK: - Tab 4: Server & LAN Settings

    @State private var serverHostInput: String = ""
    @State private var serverPortInput: String = "19188"
    @State private var localPortInput: String = "8090"
    @State private var passwordInput: String = ""

    private var serverTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                RobOSSectionCard {
                    Text("RobOS Voice Server Connection (:19188)").font(.headline).foregroundStyle(.white)
                    RobOSStatusPill(
                        text: coordinator.status.serverState.label,
                        color: coordinator.status.actionsArmed ? RobOSPalette.success : RobOSPalette.warning
                    )
                    Text("RobOS Server must be connected to execute voice commands and skills. When disconnected, the iPad records audio and text locally without running actions.")
                        .font(.caption)
                        .foregroundStyle(RobOSPalette.muted)

                    Toggle("Connect to RobOS Server", isOn: Binding(
                        get: { coordinator.config.robosServerEnabled },
                        set: { v in coordinator.updateConfig { $0.robosServerEnabled = v } }
                    ))
                    .tint(RobOSPalette.accent)

                    TextField("RobOS Server Host / LAN IP (e.g. 192.168.1.25)", text: $serverHostInput)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()

                    TextField("RobOS Voice Server Port", text: $serverPortInput)
                        .textFieldStyle(.roundedBorder)

                    HStack(spacing: 10) {
                        Button("Connect") {
                            let port = Int(serverPortInput) ?? 19188
                            coordinator.connectToServer(host: serverHostInput, port: port)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(RobOSPalette.accent)

                        Button("Scan Wi-Fi") {
                            coordinator.discoverServerOnWifi()
                        }
                        .buttonStyle(.bordered)
                    }
                }

                RobOSSectionCard {
                    Text("iPad Local Surveillance Server (:\(coordinator.config.port))").font(.headline).foregroundStyle(.white)
                    Text("Serves the browser console, recorded .wav clips, live /audio.wav monitor stream, and /api/stream SSE on your local Wi-Fi.")
                        .font(.caption)
                        .foregroundStyle(RobOSPalette.muted)

                    HStack(spacing: 10) {
                        TextField("HTTP Port", text: $localPortInput)
                            .textFieldStyle(.roundedBorder)
                        Button("Apply Port") {
                            if let p = Int(localPortInput) {
                                coordinator.updateConfig { $0.port = p }
                            }
                        }
                        .buttonStyle(.bordered)
                    }

                    if let url = coordinator.status.baseUrl {
                        EndpointCopyRowView(label: "Browser Console", url: url) {
                            DeviceTelemetryInspector.copyToClipboard(url)
                        }
                    }
                    if let wavUrl = coordinator.status.audioStreamUrl {
                        EndpointCopyRowView(label: "Live Microphone WAV", url: wavUrl) {
                            DeviceTelemetryInspector.copyToClipboard(wavUrl)
                        }
                    }

                    Toggle("HTTP Basic Authentication (iOS Keychain)", isOn: Binding(
                        get: { coordinator.config.authEnabled },
                        set: { v in coordinator.updateConfig { $0.authEnabled = v } }
                    ))
                    .tint(RobOSPalette.accent)

                    if coordinator.config.authEnabled {
                        TextField("Username", text: Binding(
                            get: { coordinator.config.username },
                            set: { u in coordinator.updateConfig { $0.username = u } }
                        ))
                        .textFieldStyle(.roundedBorder)

                        HStack(spacing: 10) {
                            SecureField("Set New Password", text: $passwordInput)
                                .textFieldStyle(.roundedBorder)
                            Button("Save Password") {
                                if !passwordInput.isEmpty {
                                    coordinator.authVault.setPassword(passwordInput)
                                    passwordInput = ""
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    Toggle("Keep Screen Awake While Open", isOn: Binding(
                        get: { coordinator.config.keepScreenAwake },
                        set: { v in coordinator.updateConfig { $0.keepScreenAwake = v } }
                    ))
                    .tint(RobOSPalette.accent)
                }
            }
            .padding(16)
        }
        .background(RobOSPalette.bgPrimary)
        .onAppear {
            serverHostInput = coordinator.config.robosServerHost
            serverPortInput = String(coordinator.config.robosServerPort)
            localPortInput = String(coordinator.config.port)
        }
    }
}
#endif
