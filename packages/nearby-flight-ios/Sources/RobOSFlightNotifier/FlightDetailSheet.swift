import Foundation
import RobOSFlightCore

#if canImport(SwiftUI)
import SwiftUI

struct FlightDetailSheet: View {
    @ObservedObject var store: FlightStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var flight: NearbyFlight
    let historyEntry: NotificationHistoryEntry?
    @State private var enrichNote: String = ""

    init(store: FlightStore, flight: NearbyFlight, historyEntry: NotificationHistoryEntry? = nil) {
        self.store = store
        self._flight = State(initialValue: flight)
        self.historyEntry = historyEntry
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Header actions
                    HStack(spacing: 10) {
                        Button {
                            let msg = FlightFormatting.announcementMessage(for: flight)
                            Task { await store.sendSpeakerAnnouncement(message: msg, isEmergency: flight.isEmergency == true) }
                        } label: {
                            Label(flight.isEmergency == true ? "Announce Emergency Loudly" : "Announce", systemImage: "speaker.wave.2.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(flight.isEmergency == true ? .red : .cyan)

                        if let url = FlightFormatting.adsbLolURL(for: flight.hex) {
                            Button {
                                openURL(url)
                            } label: {
                                Label("adsb.lol", systemImage: "globe")
                            }
                            .buttonStyle(.bordered)
                        }

                        if let url = FlightFormatting.flightAwareURL(for: flight.callsign) {
                            Button {
                                openURL(url)
                            } label: {
                                Label("FlightAware", systemImage: "airplane.departure")
                            }
                            .buttonStyle(.bordered)
                        }

                        Spacer()
                        if !enrichNote.isEmpty {
                            Text(enrichNote)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    // Aircraft Photo (from adsbdb.com when available)
                    if let photoStr = flight.aircraftMeta?.photoUrl ?? flight.aircraftMeta?.photoThumbUrl,
                       let photoURL = URL(string: photoStr), !photoStr.isEmpty {
                        AsyncImage(url: photoURL) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity, maxHeight: 220)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                            default:
                                EmptyView()
                            }
                        }
                    }

                    // Route banner
                    sectionCard("Route & Airports") {
                        if let r = flight.route, r.hasEndpoints {
                            HStack(alignment: .center) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.originCode ?? r.originIcao ?? "—")
                                        .font(.title2.bold())
                                        .foregroundStyle(.cyan)
                                    Text(r.originName ?? "Unknown Origin")
                                        .font(.subheadline.weight(.semibold))
                                    if let ap = r.originAirportName, !ap.isEmpty {
                                        Text(ap).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: "airplane")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(r.destinationCode ?? r.destinationIcao ?? "—")
                                        .font(.title2.bold())
                                        .foregroundStyle(.cyan)
                                    Text(r.destinationName ?? "Unknown Destination")
                                        .font(.subheadline.weight(.semibold))
                                    if let ap = r.destinationAirportName, !ap.isEmpty {
                                        Text(ap).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        } else {
                            Text("No public origin/destination route was published for this flight.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    // Aircraft Identity & Seating Capacity
                    sectionCard("Aircraft Identity & Capacity") {
                        let meta = flight.aircraftMeta
                        let modelText: String = {
                            if let m = meta?.manufacturer, !m.isEmpty, let t = meta?.exactType, !t.isEmpty {
                                return "\(m) \(t)\(flight.typeCode.map { " (\($0))" } ?? "")"
                            }
                            if let model = flight.aircraftModel, !model.isEmpty {
                                return "\(model)\(flight.typeCode.map { " (\($0))" } ?? "")"
                            }
                            return flight.typeCode ?? "—"
                        }()

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                            detailRow("Airline", flight.airlineName?.isEmpty == false ? flight.airlineName! : (flight.isCommercial == true ? (flight.airlinePrefix ?? "Commercial") : "Private / GA"))
                            detailRow("Callsign", flight.callsign.isEmpty ? "—" : flight.callsign)
                            detailRow("Tail Registration", flight.registration ?? meta?.registration ?? "—")
                            detailRow("ICAO24 Hex", flight.hex.isEmpty ? "—" : flight.hex.uppercased())
                            detailRow("Aircraft Type", modelText)
                            detailRow("Registered Owner", meta?.registeredOwner ?? flight.ownerOperator ?? "—")
                            detailRow("Emitter Category", flight.categoryLabel?.isEmpty == false ? "\(flight.category ?? "") — \(flight.categoryLabel!)" : (flight.category ?? "—"))
                            detailRow("People / Capacity (Est.)", flight.typicalCapacity?.label ?? "Unknown capacity")
                        }

                        Text("Note on people onboard: \(flight.typicalCapacity?.note ?? "Exact passenger count is private airline data and is not broadcast over public ADS-B.")")
                            .font(.caption)
                            .foregroundStyle(.cyan.opacity(0.9))
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.cyan.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    // Position & Audibility
                    sectionCard("Position & Audibility") {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                            detailRow("Horizontal Distance", String(format: "%.2f mi", flight.distanceMiles))
                            detailRow("3D Slant Range", flight.slantDistanceMiles.map { String(format: "%.2f mi", $0) } ?? "—")
                            detailRow("Direction / Bearing", "\(flight.compassShort ?? "") (\(flight.bearingDeg.map(String.init) ?? "—")°)")
                            detailRow("Elevation Angle", flight.elevationDeg.map { "\($0)°" } ?? "—")
                            detailRow("Coordinates", (flight.lat != nil && flight.lon != nil) ? String(format: "%.5f, %.5f", flight.lat!, flight.lon!) : "—")
                            detailRow("Audibility", FlightFormatting.reasonLabel(for: flight))
                        }
                    }

                    // Flight Telemetry & Kinematics
                    sectionCard("Flight Telemetry & Kinematics") {
                        let vrateStr: String = {
                            guard let vr = flight.verticalRateFpm else { return "—" }
                            let dir = vr > 150 ? "Climbing" : vr < -150 ? "Descending" : "Level"
                            return "\(vr > 0 ? "+" : "")\(vr) fpm (\(dir))"
                        }()
                        let speedStr: String = {
                            guard let gs = flight.groundSpeedKnots else { return "—" }
                            if let mph = flight.groundSpeedMph { return "\(gs) kt (\(mph) mph)" }
                            return "\(gs) kt"
                        }()

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                            detailRow("Barometric Altitude", flight.altitudeFeet.map { "\($0) ft" } ?? "—")
                            detailRow("GPS / Geom Altitude", flight.altGeomFeet.map { "\($0) ft" } ?? "—")
                            detailRow("Vertical Rate", vrateStr)
                            detailRow("Ground Speed", speedStr)
                            detailRow("Track / Heading", flight.trackDeg.map { "\($0)°" } ?? "—")
                            detailRow("Selected MCP Alt", flight.navAltitudeMcp.map { "\($0) ft" } ?? "—")
                            detailRow("Roll Angle", flight.rollDeg.map { String(format: "%.1f°", $0) } ?? "—")
                            detailRow("Altimeter (QNH)", flight.navQnh.map { String(format: "%.1f hPa", $0) } ?? "—")
                        }
                    }

                    // Transponder & Signal
                    sectionCard("Transponder & ADS-B Signal") {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                            detailRow("Squawk", flight.squawk?.isEmpty == false ? flight.squawk! : "—")
                            detailRow("Emergency", flight.emergency?.isEmpty == false ? flight.emergency! : "—")
                            detailRow("Signal Source", flight.signalSource?.isEmpty == false ? flight.signalSource! : "—")
                            detailRow("RSSI Signal", flight.rssi.map { String(format: "%.1f dBFS", $0) } ?? "—")
                            detailRow("Messages", flight.messages.map(String.init) ?? "—")
                            detailRow("ADS-B Version", flight.adsbVersion.map(String.init) ?? "—")
                        }
                    }

                    // Smart Speaker Notification Log (when opened from History)
                    if let h = historyEntry {
                        sectionCard("Smart Speaker Notification") {
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                                detailRow("Speaker", h.targetSpeakerName ?? h.targetSpeaker ?? "—")
                                detailRow("Status", h.ok ? "Delivered" : "Failed: \(h.error ?? "error")")
                            }
                            Text("“\(h.message)”")
                                .font(.callout)
                                .foregroundStyle(.white)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.black.opacity(0.35))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .padding()
            }
            .background(Color(red: 0.05, green: 0.07, blue: 0.09))
            .navigationTitle(FlightFormatting.displayTitle(for: flight))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .task {
                enrichNote = "Loading route & registry..."
                if let res = await store.enrichFlight(flight), res.ok {
                    if let live = res.liveAircraft, historyEntry == nil {
                        var merged = live
                        merged.route = res.route ?? live.route ?? flight.route
                        merged.aircraftMeta = res.aircraftMeta ?? flight.aircraftMeta
                        merged.audible = flight.audible
                        merged.statusReason = flight.statusReason
                        flight = merged
                    } else {
                        if let r = res.route { flight.route = r }
                        if let m = res.aircraftMeta { flight.aircraftMeta = m }
                    }
                    enrichNote = res.route != nil ? "Live route loaded" : (res.aircraftMeta != nil ? "Registry loaded" : "")
                } else {
                    enrichNote = ""
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func sectionCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption.bold())
                .foregroundStyle(.cyan)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.09, green: 0.11, blue: 0.14))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func detailRow(_ key: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(key)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value.isEmpty ? "—" : value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
        }
    }
}
#endif
