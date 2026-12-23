// GPX.swift
// Reading and writing GPX 1.1 files: routes to follow, rides to open in other map apps.

import Foundation
import CoreLocation

struct GPXFile {
    struct Stop: Equatable { var name: String; var lat: Double; var lon: Double }

    var name = ""
    var track: [CLLocationCoordinate2D] = []        // <trk>, all segments joined
    var stops: [Stop] = []                          // <rte> points, or <wpt> when there is nothing else

    /// A track is a line to follow; a handful of route points are places to visit.
    var isTrack: Bool { track.count >= 2 }

    init?(_ data: Data) {
        let p = Parser()
        let x = XMLParser(data: data)
        x.delegate = p
        guard x.parse() || !p.track.isEmpty || !p.route.isEmpty else { return nil }
        name = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
        track = p.track
        // Some planners write the whole line as a <rte> with hundreds of points.
        if track.count < 2, p.route.count > 60 {
            track = p.route.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        }
        stops = track.count >= 2 ? [] : (p.route.isEmpty ? p.places : p.route)
        guard isTrack || !stops.isEmpty else { return nil }
    }

    private final class Parser: NSObject, XMLParserDelegate {
        var name = "", track: [CLLocationCoordinate2D] = [], route: [Stop] = [], places: [Stop] = []
        private var path: [String] = [], text = "", pointName = "", lat = 0.0, lon = 0.0, valid = false

        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            path.append(e); text = ""
            guard ["trkpt", "rtept", "wpt"].contains(e) else { return }
            pointName = ""
            valid = false
            if let la = a["lat"].flatMap(Double.init), let lo = a["lon"].flatMap(Double.init),
               abs(la) <= 90, abs(lo) <= 180, la != 0 || lo != 0 { lat = la; lon = lo; valid = true }
        }
        func parser(_ p: XMLParser, foundCharacters s: String) { text += s }
        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            _ = path.popLast()
            let parent = path.last ?? ""
            switch e {
            case "name" where ["rtept", "wpt", "trkpt"].contains(parent): pointName = text
            case "name" where ["trk", "rte", "metadata"].contains(parent) && name.isEmpty: name = text
            case "trkpt" where valid: track.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
            case "rtept" where valid: route.append(Stop(name: pointName, lat: lat, lon: lon))
            case "wpt" where valid:   places.append(Stop(name: pointName, lat: lat, lon: lon))
            default: break
            }
            text = ""
        }
    }

    // MARK: Writing

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// A recorded ride. A pause of more than 5 minutes or a joined ride starts a new segment,
    /// so other apps do not draw a straight line across the gap.
    static func export(_ s: SessionSummary, name: String) -> String {
        let iso = ISO8601DateFormatter()
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="SpinMyCan" xmlns="http://www.topografix.com/GPX/1/1" \
        xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v2">
          <metadata><name>\(escape(name))</name><time>\(iso.string(from: s.startTime))</time></metadata>
          <trk><name>\(escape(name))</name><trkseg>

        """
        let joins = Set(s.mergedSegmentBoundaries ?? [])
        var last: Date?
        for (i, p) in s.points.enumerated() where p.latitude != 0 || p.longitude != 0 {
            if let last, p.timestamp.timeIntervalSince(last) > 300 || joins.contains(i) { out += "  </trkseg><trkseg>\n" }
            last = p.timestamp
            out += String(format: "    <trkpt lat=\"%.6f\" lon=\"%.6f\"><ele>%.1f</ele><time>%@</time>"
                          + "<extensions><gpxtpx:TrackPointExtension><gpxtpx:speed>%.2f</gpxtpx:speed></gpxtpx:TrackPointExtension></extensions></trkpt>\n",
                          p.latitude, p.longitude, p.altitudeM, iso.string(from: p.timestamp), p.speedKmh / 3.6)
        }
        return out + "  </trkseg></trk>\n</gpx>\n"
    }
}
