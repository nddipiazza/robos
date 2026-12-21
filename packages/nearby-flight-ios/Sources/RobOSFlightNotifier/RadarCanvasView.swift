import Foundation
import RobOSFlightCore

#if canImport(SwiftUI)
import SwiftUI

struct RadarCanvasView: View {
    let flights: [NearbyFlight]
    let maxDistanceMiles: Double
    let radarRadiusMiles: Double

    var body: some View {
        let maxR = max(radarRadiusMiles, maxDistanceMiles, 3.0)
        Canvas { context, size in
            let cx = size.width / 2
            let cy = size.height / 2
            let outerR = min(cx, cy) - 24
            let audibleR = max(18.0, (maxDistanceMiles / maxR) * outerR)

            // Outer backdrop circle
            let bgCircle = Path(ellipseIn: CGRect(x: cx - outerR, y: cy - outerR, width: outerR * 2, height: outerR * 2))
            context.fill(bgCircle, with: .radialGradient(
                Gradient(colors: [Color(red: 0.06, green: 0.13, blue: 0.18), Color(red: 0.03, green: 0.05, blue: 0.08)]),
                center: CGPoint(x: cx, y: cy),
                startRadius: 0,
                endRadius: outerR
            ))

            // Range rings
            for frac in [0.33, 0.66, 1.0] {
                let r = outerR * frac
                let ring = Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
                context.stroke(ring, with: .color(Color.cyan.opacity(0.22)), lineWidth: 1)
            }

            // Crosshairs
            var cross = Path()
            cross.move(to: CGPoint(x: cx - outerR, y: cy))
            cross.addLine(to: CGPoint(x: cx + outerR, y: cy))
            cross.move(to: CGPoint(x: cx, y: cy - outerR))
            cross.addLine(to: CGPoint(x: cx, y: cy + outerR))
            context.stroke(cross, with: .color(Color.cyan.opacity(0.18)), lineWidth: 1)

            // Audible zone ring
            let audCircle = Path(ellipseIn: CGRect(x: cx - audibleR, y: cy - audibleR, width: audibleR * 2, height: audibleR * 2))
            context.fill(audCircle, with: .color(Color.green.opacity(0.09)))
            context.stroke(
                audCircle,
                with: .color(Color.green.opacity(0.8)),
                style: StrokeStyle(lineWidth: 1.8, dash: [6, 4])
            )

            // Compass labels
            let compassColor = Color.gray.opacity(0.85)
            context.draw(Text("N").font(.caption2.bold()).foregroundColor(compassColor), at: CGPoint(x: cx, y: cy - outerR - 11))
            context.draw(Text("S").font(.caption2.bold()).foregroundColor(compassColor), at: CGPoint(x: cx, y: cy + outerR + 11))
            context.draw(Text("E").font(.caption2.bold()).foregroundColor(compassColor), at: CGPoint(x: cx + outerR + 11, y: cy))
            context.draw(Text("W").font(.caption2.bold()).foregroundColor(compassColor), at: CGPoint(x: cx - outerR - 11, y: cy))

            // Home marker
            let homeDot = Path(ellipseIn: CGRect(x: cx - 4.5, y: cy - 4.5, width: 9, height: 9))
            context.fill(homeDot, with: .color(Color.cyan))

            // Aircraft blips
            for flight in flights {
                let frac = min(1.0, flight.distanceMiles / maxR)
                let bearing = Double(flight.bearingDeg ?? 0)
                let rad = (bearing - 90.0) * .pi / 180.0
                let x = cx + cos(rad) * (frac * outerR)
                let y = cy + sin(rad) * (frac * outerR)

                let color: Color
                if flight.isEmergency == true {
                    color = .red
                } else if flight.audible == true {
                    color = (flight.inCooldown == true) ? .yellow : .green
                } else {
                    color = .cyan
                }

                if let track = flight.trackDeg {
                    let tRad = (Double(track) - 90.0) * .pi / 180.0
                    var vec = Path()
                    vec.move(to: CGPoint(x: x, y: y))
                    vec.addLine(to: CGPoint(x: x + cos(tRad) * 14, y: y + sin(tRad) * 14))
                    context.stroke(vec, with: .color(color), lineWidth: 1.6)
                }

                let dotR: CGFloat = (flight.audible == true) ? 5.5 : 4.2
                let dot = Path(ellipseIn: CGRect(x: x - dotR, y: y - dotR, width: dotR * 2, height: dotR * 2))
                context.fill(dot, with: .color(color))

                let label = flight.callsign.isEmpty ? flight.hex.uppercased() : flight.callsign
                context.draw(
                    Text(label).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundColor(.white),
                    at: CGPoint(x: x + 8, y: y - 7),
                    anchor: .leading
                )
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
#endif
