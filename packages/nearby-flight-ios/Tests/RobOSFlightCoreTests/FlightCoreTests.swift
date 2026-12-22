import XCTest
@testable import RobOSFlightCore

final class FlightCoreTests: XCTestCase {
    func testNormalizeServerURL() {
        XCTAssertEqual(FlightFormatting.normalizeServerURL("192.168.1.25:19240/"), "http://192.168.1.25:19240")
        XCTAssertEqual(FlightFormatting.normalizeServerURL("https://flights.local///"), "https://flights.local")
        XCTAssertEqual(FlightFormatting.normalizeServerURL(""), "http://192.168.1.25:19240")
    }

    func testAnnouncementFormattingWithRoute() {
        let flight = NearbyFlight(
            hex: "aa7e7c",
            callsign: "UAL1108",
            airlineName: "United Airlines",
            flightNumber: "1108",
            aircraftModel: "Boeing 737",
            altitudeFeet: 2975,
            distanceMiles: 2.5,
            compassFull: "north",
            route: FlightRoute(originCode: "DEN", originName: "Denver", destinationCode: "MSN", destinationName: "Madison")
        )

        XCTAssertEqual(
            FlightFormatting.announcementMessage(for: flight),
            "Flight overhead — United Airlines Flight 1108, Boeing 737, travelling from Denver to Madison."
        )
        XCTAssertEqual(FlightFormatting.routeSummary(for: flight.route), "Denver → Madison")
        XCTAssertEqual(FlightFormatting.adsbLolURL(for: flight.hex)?.absoluteString, "https://globe.adsb.lol/?icao=aa7e7c")
        XCTAssertEqual(FlightFormatting.flightAwareURL(for: flight.callsign)?.absoluteString, "https://www.flightaware.com/live/flight/UAL1108")
    }

    func testAbbreviateSpokenAircraftModel() {
        XCTAssertEqual(FlightFormatting.abbreviateSpokenAircraftModel("PIPER PA-28-140/150/160/180"), "PIPER PA-28")
        XCTAssertEqual(FlightFormatting.abbreviateSpokenAircraftModel("EMBRAER ERJ-170-200LR"), "EMBRAER ERJ-170")
        XCTAssertEqual(FlightFormatting.abbreviateSpokenAircraftModel("Cessna 172 / 182 / 206"), "Cessna 172")
        XCTAssertEqual(FlightFormatting.abbreviateSpokenAircraftModel("Bombardier CRJ-700"), "Bombardier CRJ-700")
        XCTAssertEqual(FlightFormatting.abbreviateSpokenAircraftModel("HAWKER BEECHCRAFT Hawker 750/850"), "HAWKER BEECHCRAFT Hawker 750/850")

        let piper = NearbyFlight(
            hex: "ad0b25",
            callsign: "N94DL",
            aircraftModel: "PIPER PA-28-140/150/160/180",
            altitudeFeet: 2550,
            distanceMiles: 1.27,
            compassFull: "north",
            route: FlightRoute(originCode: "OSH", originName: "Wittman", destinationCode: "MSN", destinationName: "Madison")
        )
        XCTAssertEqual(
            FlightFormatting.announcementMessage(for: piper),
            "Flight overhead — Flight N94DL, PIPER PA-28, travelling from Wittman to Madison."
        )
    }

    func testEmergencyAnnouncementFormatting() {
        var flight = NearbyFlight(
            hex: "aa7e7c",
            callsign: "UAL1108",
            airlineName: "United Airlines",
            flightNumber: "1108",
            aircraftModel: "Boeing 737",
            altitudeFeet: 2900,
            distanceMiles: 1.4,
            compassFull: "north",
            route: FlightRoute(originCode: "DEN", originName: "Denver", destinationCode: "MSN", destinationName: "Madison")
        )
        flight.squawk = "7700"
        flight.isEmergency = true
        flight.emergencyCode = "7700"
        flight.spokenEmergency = "General emergency, squawk 7700"

        let msg = FlightFormatting.announcementMessage(for: flight)
        XCTAssertTrue(msg.hasPrefix("EMERGENCY ALERT! EMERGENCY ALERT! General emergency, squawk 7700!"))
        XCTAssertTrue(msg.contains("United Airlines Flight 1108"))
        XCTAssertTrue(msg.contains("travelling from Denver to Madison"))
        XCTAssertEqual(FlightFormatting.reasonLabel(for: flight), "EMERGENCY 7700")
    }

    func testDecodeServiceStatusJSON() throws {
        let json = """
        {
          "ok": true,
          "service": "robos-nearby-flight",
          "hostname": "plexbigass",
          "state": "monitoring",
          "configured": true,
          "enabled": true,
          "audibleCount": 1,
          "radarCount": 1,
          "totalNotifications": 1,
          "config": {
            "configured": true,
            "enabled": true,
            "location": {
              "streetAddress": "123 Main St, Madison, WI",
              "displayName": "123 Main St, Madison, WI",
              "lat": 43.1,
              "lon": -89.3
            },
            "speaker": {
              "target": "192.168.1.10",
              "targetName": "Kitchen speaker",
              "voice": "af_heart",
              "engine": "kokoro",
              "prependChime": true,
              "volume": 65
            },
            "detection": {
              "maxDistanceMiles": 3.0,
              "radarRadiusMiles": 15.0,
              "maxAltitudeFeet": 12000,
              "minAltitudeFeet": 300,
              "commercialOnly": false,
              "pollIntervalSeconds": 30,
              "cooldownMinutes": 15,
              "apiProvider": "auto",
              "announcementStyle": "detailed",
              "lookupRoutes": true
            },
            "quietHours": {
              "enabled": false,
              "start": "22:00",
              "end": "07:00"
            }
          },
          "flights": [
            {
              "hex": "aa7e7c",
              "callsign": "UAL1108",
              "airlineName": "United Airlines",
              "flightNumber": "1108",
              "typeCode": "B738",
              "aircraftModel": "Boeing 737",
              "distanceMiles": 1.8,
              "altitudeFeet": 3200,
              "groundSpeedKnots": 165,
              "bearingDeg": 45,
              "compassShort": "NE",
              "compassFull": "northeast",
              "audible": true,
              "statusReason": "overhead_audible",
              "typicalCapacity": {
                "label": "~162–189 seats (typical)",
                "minSeats": 162,
                "maxSeats": 189,
                "isCargo": false,
                "note": "Exact passenger count is private airline data."
              },
              "route": {
                "provider": "fr24-live",
                "originCode": "DEN",
                "originName": "Denver",
                "destinationCode": "MSN",
                "destinationName": "Madison"
              }
            }
          ],
          "history": [],
          "speakers": [
            { "ip": "192.168.1.10", "name": "Kitchen speaker", "online": true }
          ]
        }
        """

        let decoded = try JSONDecoder().decode(FlightServiceStatus.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.hostname, "plexbigass")
        XCTAssertEqual(decoded.state, "monitoring")
        XCTAssertEqual(decoded.flights.count, 1)
        XCTAssertEqual(decoded.flights[0].route?.originName, "Denver")
        XCTAssertEqual(decoded.flights[0].typicalCapacity?.minSeats, 162)
        XCTAssertEqual(decoded.speakers?.first?.name, "Kitchen speaker")
        XCTAssertEqual(decoded.config.speaker.volume, 65)
    }
}
