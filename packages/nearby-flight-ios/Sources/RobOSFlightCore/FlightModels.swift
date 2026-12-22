import Foundation

public struct FlightLocationConfig: Codable, Equatable, Sendable {
    public var streetAddress: String
    public var displayName: String
    public var lat: Double?
    public var lon: Double?
    public var geocodedAt: String?
    public var geocodeProvider: String?

    public init(
        streetAddress: String = "",
        displayName: String = "",
        lat: Double? = nil,
        lon: Double? = nil,
        geocodedAt: String? = nil,
        geocodeProvider: String? = nil
    ) {
        self.streetAddress = streetAddress
        self.displayName = displayName
        self.lat = lat
        self.lon = lon
        self.geocodedAt = geocodedAt
        self.geocodeProvider = geocodeProvider
    }
}

public struct FlightSpeakerConfig: Codable, Equatable, Sendable {
    public var target: String
    public var targetName: String
    public var voice: String
    public var engine: String
    public var prependChime: Bool
    public var volume: Double?

    public init(
        target: String = "",
        targetName: String = "",
        voice: String = "af_heart",
        engine: String = "kokoro",
        prependChime: Bool = true,
        volume: Double? = nil
    ) {
        self.target = target
        self.targetName = targetName
        self.voice = voice
        self.engine = engine
        self.prependChime = prependChime
        self.volume = volume
    }
}

public struct FlightDetectionConfig: Codable, Equatable, Sendable {
    public var maxDistanceMiles: Double
    public var radarRadiusMiles: Double
    public var maxAltitudeFeet: Int
    public var minAltitudeFeet: Int
    public var commercialOnly: Bool
    public var pollIntervalSeconds: Int
    public var adaptivePolling: Bool?
    public var cooldownMinutes: Int
    public var apiProvider: String
    public var announcementStyle: String
    public var lookupRoutes: Bool

    public init(
        maxDistanceMiles: Double = 3.0,
        radarRadiusMiles: Double = 15.0,
        maxAltitudeFeet: Int = 12000,
        minAltitudeFeet: Int = 300,
        commercialOnly: Bool = false,
        pollIntervalSeconds: Int = 30,
        cooldownMinutes: Int = 15,
        apiProvider: String = "auto",
        announcementStyle: String = "detailed",
        lookupRoutes: Bool = true
    ) {
        self.maxDistanceMiles = maxDistanceMiles
        self.radarRadiusMiles = radarRadiusMiles
        self.maxAltitudeFeet = maxAltitudeFeet
        self.minAltitudeFeet = minAltitudeFeet
        self.commercialOnly = commercialOnly
        self.pollIntervalSeconds = pollIntervalSeconds
        self.cooldownMinutes = cooldownMinutes
        self.apiProvider = apiProvider
        self.announcementStyle = announcementStyle
        self.lookupRoutes = lookupRoutes
    }
}

public struct FlightQuietHoursConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var start: String
    public var end: String

    public init(enabled: Bool = false, start: String = "22:00", end: String = "07:00") {
        self.enabled = enabled
        self.start = start
        self.end = end
    }
}

public struct FlightServiceConfig: Codable, Equatable, Sendable {
    public var version: Int?
    public var configured: Bool
    public var enabled: Bool
    public var location: FlightLocationConfig
    public var speaker: FlightSpeakerConfig
    public var detection: FlightDetectionConfig
    public var quietHours: FlightQuietHoursConfig
    public var updatedAt: String?

    public init(
        version: Int? = 1,
        configured: Bool = false,
        enabled: Bool = false,
        location: FlightLocationConfig = FlightLocationConfig(),
        speaker: FlightSpeakerConfig = FlightSpeakerConfig(),
        detection: FlightDetectionConfig = FlightDetectionConfig(),
        quietHours: FlightQuietHoursConfig = FlightQuietHoursConfig(),
        updatedAt: String? = nil
    ) {
        self.version = version
        self.configured = configured
        self.enabled = enabled
        self.location = location
        self.speaker = speaker
        self.detection = detection
        self.quietHours = quietHours
        self.updatedAt = updatedAt
    }
}

public struct FlightRoute: Codable, Equatable, Sendable {
    public var provider: String?
    public var airlineName: String?
    public var callsignIata: String?
    public var airportCodes: String?
    public var originCode: String?
    public var originIcao: String?
    public var originIata: String?
    public var originName: String?
    public var originAirportName: String?
    public var originCountry: String?
    public var destinationCode: String?
    public var destinationIcao: String?
    public var destinationIata: String?
    public var destinationName: String?
    public var destinationAirportName: String?
    public var destinationCountry: String?

    public init(
        provider: String? = nil,
        originCode: String? = nil,
        originName: String? = nil,
        originAirportName: String? = nil,
        originCountry: String? = nil,
        destinationCode: String? = nil,
        destinationName: String? = nil,
        destinationAirportName: String? = nil,
        destinationCountry: String? = nil
    ) {
        self.provider = provider
        self.originCode = originCode
        self.originName = originName
        self.originAirportName = originAirportName
        self.originCountry = originCountry
        self.destinationCode = destinationCode
        self.destinationName = destinationName
        self.destinationAirportName = destinationAirportName
        self.destinationCountry = destinationCountry
    }

    public var hasEndpoints: Bool {
        let o = (originCode ?? originName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let d = (destinationCode ?? destinationName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return !o.isEmpty || !d.isEmpty
    }
}

public struct AircraftCapacity: Codable, Equatable, Sendable {
    public var label: String?
    public var minSeats: Int?
    public var maxSeats: Int?
    public var isCargo: Bool?
    public var note: String?

    public init(label: String? = nil, minSeats: Int? = nil, maxSeats: Int? = nil, isCargo: Bool? = nil, note: String? = nil) {
        self.label = label
        self.minSeats = minSeats
        self.maxSeats = maxSeats
        self.isCargo = isCargo
        self.note = note
    }
}

public struct AircraftRegistryMeta: Codable, Equatable, Sendable {
    public var manufacturer: String?
    public var exactType: String?
    public var icaoType: String?
    public var registration: String?
    public var registeredOwner: String?
    public var ownerCountry: String?
    public var photoUrl: String?
    public var photoThumbUrl: String?
    public var provider: String?

    public init(
        manufacturer: String? = nil,
        exactType: String? = nil,
        icaoType: String? = nil,
        registration: String? = nil,
        registeredOwner: String? = nil,
        ownerCountry: String? = nil,
        photoUrl: String? = nil,
        photoThumbUrl: String? = nil,
        provider: String? = nil
    ) {
        self.manufacturer = manufacturer
        self.exactType = exactType
        self.icaoType = icaoType
        self.registration = registration
        self.registeredOwner = registeredOwner
        self.ownerCountry = ownerCountry
        self.photoUrl = photoUrl
        self.photoThumbUrl = photoThumbUrl
        self.provider = provider
    }
}

public struct NearbyFlight: Codable, Identifiable, Equatable, Sendable {
    public var hex: String
    public var callsign: String
    public var registration: String?
    public var airlinePrefix: String?
    public var airlineName: String?
    public var flightNumber: String?
    public var isCommercial: Bool?
    public var typeCode: String?
    public var aircraftModel: String?
    public var rawDescription: String?
    public var ownerOperator: String?
    public var yearBuilt: String?
    public var category: String?
    public var categoryLabel: String?
    public var typicalCapacity: AircraftCapacity?
    public var isMilitary: Bool?
    public var lat: Double?
    public var lon: Double?
    public var onGround: Bool?
    public var altitudeFeet: Int?
    public var altGeomFeet: Int?
    public var navAltitudeMcp: Int?
    public var navQnh: Double?
    public var groundSpeedKnots: Int?
    public var groundSpeedMph: Int?
    public var iasKnots: Int?
    public var tasKnots: Int?
    public var mach: Double?
    public var trackDeg: Int?
    public var trueHeadingDeg: Int?
    public var magHeadingDeg: Int?
    public var rollDeg: Double?
    public var verticalRateFpm: Int?
    public var squawk: String?
    public var emergency: String?
    public var isEmergency: Bool?
    public var emergencyCode: String?
    public var emergencyLabel: String?
    public var spokenEmergency: String?
    public var signalSource: String?
    public var rssi: Double?
    public var messages: Int?
    public var seenSec: Double?
    public var seenPosSec: Double?
    public var adsbVersion: Int?
    public var nic: Int?
    public var nacP: Int?
    public var sil: Int?
    public var distanceMiles: Double
    public var distanceNm: Double?
    public var slantDistanceMiles: Double?
    public var bearingDeg: Int?
    public var compassShort: String?
    public var compassFull: String?
    public var elevationDeg: Int?
    public var audible: Bool?
    public var statusReason: String?
    public var inCooldown: Bool?
    public var lastNotifiedAt: String?
    public var route: FlightRoute?
    public var aircraftMeta: AircraftRegistryMeta?

    public var id: String {
        "\(hex.isEmpty ? callsign : hex)-\(callsign)"
    }

    public init(
        hex: String = "",
        callsign: String = "",
        registration: String? = nil,
        airlineName: String? = nil,
        flightNumber: String? = nil,
        isCommercial: Bool? = nil,
        typeCode: String? = nil,
        aircraftModel: String? = nil,
        typicalCapacity: AircraftCapacity? = nil,
        lat: Double? = nil,
        lon: Double? = nil,
        altitudeFeet: Int? = nil,
        groundSpeedKnots: Int? = nil,
        trackDeg: Int? = nil,
        distanceMiles: Double = 0,
        bearingDeg: Int? = nil,
        compassShort: String? = nil,
        compassFull: String? = nil,
        audible: Bool? = nil,
        statusReason: String? = nil,
        inCooldown: Bool? = nil,
        route: FlightRoute? = nil,
        aircraftMeta: AircraftRegistryMeta? = nil
    ) {
        self.hex = hex
        self.callsign = callsign
        self.registration = registration
        self.airlineName = airlineName
        self.flightNumber = flightNumber
        self.isCommercial = isCommercial
        self.typeCode = typeCode
        self.aircraftModel = aircraftModel
        self.typicalCapacity = typicalCapacity
        self.lat = lat
        self.lon = lon
        self.altitudeFeet = altitudeFeet
        self.groundSpeedKnots = groundSpeedKnots
        self.trackDeg = trackDeg
        self.distanceMiles = distanceMiles
        self.bearingDeg = bearingDeg
        self.compassShort = compassShort
        self.compassFull = compassFull
        self.audible = audible
        self.statusReason = statusReason
        self.inCooldown = inCooldown
        self.route = route
        self.aircraftMeta = aircraftMeta
    }
}

public struct NotificationHistoryEntry: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var timestamp: String
    public var callsign: String
    public var hex: String?
    public var registration: String?
    public var airlineName: String?
    public var aircraftModel: String?
    public var typeCode: String?
    public var typicalCapacity: AircraftCapacity?
    public var isEmergency: Bool?
    public var emergencyCode: String?
    public var emergencyLabel: String?
    public var route: FlightRoute?
    public var distanceMiles: Double
    public var altitudeFeet: Int?
    public var compassShort: String?
    public var compassFull: String?
    public var groundSpeedKnots: Int?
    public var targetSpeaker: String?
    public var targetSpeakerName: String?
    public var message: String
    public var ok: Bool
    public var error: String?
    public var provider: String?
    public var flightDetails: NearbyFlight?

    public func toNearbyFlight() -> NearbyFlight {
        if var detail = flightDetails {
            if detail.route == nil { detail.route = route }
            if detail.typicalCapacity == nil { detail.typicalCapacity = typicalCapacity }
            return detail
        }
        return NearbyFlight(
            hex: hex ?? "",
            callsign: callsign,
            registration: registration,
            airlineName: airlineName,
            typeCode: typeCode,
            aircraftModel: aircraftModel,
            typicalCapacity: typicalCapacity,
            altitudeFeet: altitudeFeet,
            groundSpeedKnots: groundSpeedKnots,
            distanceMiles: distanceMiles,
            compassShort: compassShort,
            compassFull: compassFull,
            audible: true,
            statusReason: "overhead_audible",
            route: route
        )
    }
}

public struct SmartSpeaker: Codable, Identifiable, Equatable, Sendable {
    public var ip: String
    public var name: String?
    public var model: String?
    public var `protocol`: String?
    public var online: Bool?

    public var id: String { ip }

    public var displayLabel: String {
        let title = (name?.isEmpty == false ? name! : ip)
        let status = (online == false) ? "Offline" : "Online"
        return "\(title) (\(ip)) [\(status)]"
    }
}

public struct ProviderApiUsage: Codable, Equatable, Sendable {
    public var callsToday: Int?
    public var callsLifetime: Int?
    public var errorsToday: Int?
    public var dailyBudget: Int?
    public var rateLimitLimit: Int?
    public var rateLimitRemaining: Int?
}

public struct ApiUsageSnapshot: Codable, Equatable, Sendable {
    public var todayDate: String?
    public var totalCallsToday: Int
    public var totalCallsLifetime: Int?
    public var totalErrorsToday: Int?
    public var providers: [String: ProviderApiUsage]?
}

public struct FlightServiceStatus: Codable, Equatable, Sendable {
    public var ok: Bool
    public var service: String?
    public var version: String?
    public var hostname: String?
    public var state: String
    public var configured: Bool
    public var enabled: Bool
    public var quietHoursActive: Bool?
    public var uptimeSec: Int?
    public var lastPollAt: String?
    public var lastProvider: String?
    public var lastError: String?
    public var totalPolls: Int?
    public var totalNotifications: Int?
    public var audibleCount: Int?
    public var radarCount: Int?
    public var currentPollIntervalSeconds: Int?
    public var pollingMode: String?
    public var apiUsage: ApiUsageSnapshot?
    public var config: FlightServiceConfig
    public var flights: [NearbyFlight]
    public var history: [NotificationHistoryEntry]
    public var speakers: [SmartSpeaker]?
    public var speakerBridgeError: String?
}

public struct GeocodeCandidate: Codable, Identifiable, Equatable, Sendable {
    public var displayName: String
    public var lat: Double
    public var lon: Double
    public var type: String?
    public var provider: String?

    public var id: String { "\(displayName)-\(lat)-\(lon)" }
}

public struct GeocodeResponse: Codable, Equatable, Sendable {
    public var ok: Bool
    public var provider: String?
    public var streetAddress: String?
    public var displayName: String?
    public var lat: Double?
    public var lon: Double?
    public var candidates: [GeocodeCandidate]?
    public var error: String?
}

public struct EnrichFlightResponse: Codable, Equatable, Sendable {
    public var ok: Bool
    public var liveAircraft: NearbyFlight?
    public var route: FlightRoute?
    public var aircraftMeta: AircraftRegistryMeta?
    public var error: String?
}

public struct PollActionResponse: Codable, Equatable, Sendable {
    public var ok: Bool?
    public var skipped: Bool?
    public var reason: String?
    public var provider: String?
    public var audibleCount: Int?
    public var error: String?
    public var status: FlightServiceStatus?
}

public struct ConfigActionResponse: Codable, Equatable, Sendable {
    public var ok: Bool
    public var error: String?
    public var config: FlightServiceConfig?
    public var status: FlightServiceStatus?
}

public struct SpeakerScanResponse: Codable, Equatable, Sendable {
    public var ok: Bool
    public var speakers: [SmartSpeaker]?
    public var error: String?
}

public struct SpeakerTestResponse: Codable, Equatable, Sendable {
    public var ok: Bool
    public var target: String?
    public var message: String?
    public var error: String?
}

public enum FlightFormatting {
    public static func normalizeServerURL(_ raw: String, fallback: String = "http://192.168.1.25:19240") -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { trimmed = fallback }
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "http://\(trimmed)"
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    public static func displayTitle(for flight: NearbyFlight) -> String {
        if let airline = flight.airlineName, !airline.isEmpty,
           let num = flight.flightNumber, !num.isEmpty {
            return "\(airline) Flight \(num)"
        }
        if !flight.callsign.isEmpty {
            return flight.callsign
        }
        return flight.hex.isEmpty ? "Unknown Aircraft" : flight.hex.uppercased()
    }

    public static func cleanCity(_ raw: String?) -> String {
        let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "" }
        return s.components(separatedBy: "/").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? s
    }

    public static func routeSummary(for route: FlightRoute?) -> String {
        guard let r = route else { return "" }
        let o = cleanCity(r.originName ?? r.originCode)
        let d = cleanCity(r.destinationName ?? r.destinationCode)
        if !o.isEmpty && !d.isEmpty { return "\(o) → \(d)" }
        if !d.isEmpty { return "To \(d)" }
        if !o.isEmpty { return "From \(o)" }
        return ""
    }

    public static func abbreviateSpokenAircraftModel(_ model: String?) -> String {
        let raw = (model ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "" }
        let sepCount = raw.filter { $0 == "-" || $0 == "/" }.count
        guard sepCount > 1 else { return raw }

        let slashCollapsed = raw.replacingOccurrences(
            of: #"\s*/\s*"#,
            with: "/",
            options: .regularExpression
        )
        let normalized = slashCollapsed.replacingOccurrences(
            of: #"(\w)\s*-\s*(\d)"#,
            with: "$1-$2",
            options: .regularExpression
        )

        let tokens = normalized
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .map { token -> String in
                var t = token
                if let slashIdx = t.firstIndex(of: "/"), slashIdx > t.startIndex {
                    t = String(t[..<slashIdx])
                }
                let dashParts = t.split(separator: "-", omittingEmptySubsequences: true)
                if dashParts.count > 2 {
                    t = "\(dashParts[0])-\(dashParts[1])"
                }
                return t
            }
            .filter { !$0.isEmpty }

        return tokens.joined(separator: " ")
    }

    public static func announcementMessage(for flight: NearbyFlight) -> String {
        let identity: String
        if let airline = flight.airlineName, !airline.isEmpty,
           let num = flight.flightNumber, !num.isEmpty {
            identity = "\(airline) Flight \(num)"
        } else if !flight.callsign.isEmpty && flight.callsign != "UNKNOWN" {
            identity = "Flight \(flight.callsign)"
        } else {
            identity = "An aircraft"
        }

        let spokenModel = abbreviateSpokenAircraftModel(flight.aircraftModel)

        let isEm = (flight.isEmergency == true)
            || flight.squawk == "7700"
            || flight.squawk == "7600"
            || flight.squawk == "7500"
            || {
                let e = (flight.emergency ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return !e.isEmpty && e != "none" && e != "0" && e != "normal"
            }()

        if isEm {
            let spokenEm = (flight.spokenEmergency?.isEmpty == false)
                ? flight.spokenEmergency!
                : (flight.emergencyLabel?.isEmpty == false ? flight.emergencyLabel! : "Emergency status declared")
            var emParts = [
                "EMERGENCY ALERT! EMERGENCY ALERT! \(spokenEm)!",
                "Flight overhead — \(identity)",
            ]
            if !spokenModel.isEmpty {
                emParts.append(spokenModel)
            }
            let orig = cleanCity(flight.route?.originName ?? flight.route?.originCode)
            let dest = cleanCity(flight.route?.destinationName ?? flight.route?.destinationCode)
            if !orig.isEmpty && !dest.isEmpty {
                emParts.append("travelling from \(orig) to \(dest)")
            } else if !dest.isEmpty {
                emParts.append("headed to \(dest)")
            }
            let dist = flight.distanceMiles < 0.25
                ? "directly overhead"
                : String(format: "%.1f miles %@", flight.distanceMiles, flight.compassFull ?? "")
                    .trimmingCharacters(in: .whitespaces)
            if let alt = flight.altitudeFeet {
                let rounded = (alt / 100) * 100
                emParts.append("passing \(dist) at \(rounded) feet")
            } else {
                emParts.append("passing \(dist)")
            }
            return emParts.joined(separator: ", ").replacingOccurrences(of: "!, ", with: "! ") + "!"
        }

        var parts = ["Flight overhead — \(identity)"]
        if !spokenModel.isEmpty {
            parts.append(spokenModel)
        }
        let orig = cleanCity(flight.route?.originName ?? flight.route?.originCode)
        let dest = cleanCity(flight.route?.destinationName ?? flight.route?.destinationCode)
        if !orig.isEmpty && !dest.isEmpty {
            parts.append("travelling from \(orig) to \(dest)")
        } else if !dest.isEmpty {
            parts.append("headed to \(dest)")
        } else if !orig.isEmpty {
            parts.append("departing \(orig)")
        } else {
            let dist = flight.distanceMiles < 0.25
                ? "directly overhead"
                : String(format: "%.1f miles %@", flight.distanceMiles, flight.compassFull ?? "")
                    .trimmingCharacters(in: .whitespaces)
            if let alt = flight.altitudeFeet {
                let rounded = (alt / 100) * 100
                parts.append("passing \(dist) at \(rounded) feet")
            } else {
                parts.append("passing \(dist)")
            }
        }
        return parts.joined(separator: ", ") + "."
    }

    public static func reasonLabel(for flight: NearbyFlight) -> String {
        if flight.isEmergency == true {
            if let code = flight.emergencyCode, !code.isEmpty {
                return "EMERGENCY \(code)"
            }
            return "EMERGENCY"
        }
        if flight.audible == true && flight.inCooldown == true { return "Announced" }
        if flight.audible == true { return "Audible Overhead" }
        switch flight.statusReason {
        case "outside_distance": return "Outside Radius"
        case "above_max_altitude": return "Above Ceiling"
        case "below_min_altitude": return "Low / Ground"
        case "on_ground": return "On Ground"
        case "non_commercial": return "Non-Commercial"
        case "no_altitude": return "No Altitude"
        default: return "Nearby"
        }
    }

    public static func adsbLolURL(for hex: String) -> URL? {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty else { return nil }
        return URL(string: "https://globe.adsb.lol/?icao=\(cleaned)")
    }

    public static func flightAwareURL(for callsign: String) -> URL? {
        let cleaned = callsign.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleaned.isEmpty && cleaned != "UNKNOWN" else { return nil }
        return URL(string: "https://www.flightaware.com/live/flight/\(cleaned)")
    }
}
