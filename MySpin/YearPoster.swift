// YearPoster.swift
// The season on one picture, ready for a story: all the roads as glowing lines, kilometres,
// months, records and the song of the season.

import SwiftUI
import UniformTypeIdentifiers
import CoreLocation

struct YearPosterOptions: Codable, Equatable {
    var topSpeed = true
    var song = true
    var watermark = true
}

enum YearPoster {
    static let size = CGSize(width: 1080, height: 1920)

    static func render(_ s: SeasonStats, runs: [RoadHeat.Run], options: YearPosterOptions) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
        return UIGraphicsImageRenderer(size: size, format: fmt).image { c in draw(s, runs, options, c.cgContext) }
    }

    private static let accent = UIColor(red: 1.0, green: 0.27, blue: 0.16, alpha: 1)

    private static func font(_ size: CGFloat, _ w: UIFont.Weight) -> UIFont {
        let b = UIFont.systemFont(ofSize: size, weight: w)
        return b.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? b
    }

    @discardableResult
    private static func text(_ t: String, _ at: CGPoint, _ size: CGFloat, _ w: UIFont.Weight, _ color: UIColor = .white,
                             align: NSTextAlignment = .center, kern: CGFloat = 0, maxWidth: CGFloat = 960) -> CGSize {
        var size = size
        var a: [NSAttributedString.Key: Any] = [:], z = CGSize.zero
        repeat {                                            // long numbers and titles shrink instead of running out
            a = [.font: font(size, w), .foregroundColor: color, .kern: kern]
            z = (t as NSString).size(withAttributes: a)
            size *= 0.94
        } while z.width > maxWidth && size > 14
        let x = align == .center ? at.x - z.width / 2 : (align == .right ? at.x - z.width : at.x)
        (t as NSString).draw(at: CGPoint(x: x, y: at.y), withAttributes: a)
        return z
    }

    private static func draw(_ s: SeasonStats, _ runs: [RoadHeat.Run], _ o: YearPosterOptions, _ ctx: CGContext) {
        let W = size.width, mid = W / 2, dim = UIColor(white: 1, alpha: 0.6)
        let colors = [UIColor(red: 0.16, green: 0.04, blue: 0.10, alpha: 1).cgColor, UIColor(red: 0.05, green: 0.03, blue: 0.07, alpha: 1).cgColor,
                      UIColor(red: 0.10, green: 0.03, blue: 0.05, alpha: 1).cgColor] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.5, 1]) {
            ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }

        text(s.year == nil ? String(localized: "WSZYSTKIE SEZONY") : String(localized: "MÓJ SEZON"), CGPoint(x: mid, y: 90), 38, .bold, dim, kern: 12)
        if let y = s.year { text(String(y), CGPoint(x: mid, y: 126), 190, .black) }

        roads(runs, in: CGRect(x: 90, y: 370, width: W - 180, height: 620), ctx)

        let km = text(Int(s.km.rounded()).formatted(), CGPoint(x: mid - 20, y: 1010), 190, .black, maxWidth: 780)
        text("km", CGPoint(x: mid - 20 + km.width / 2 + 16, y: 1010 + km.height * 0.55), 56, .bold, accent, align: .left)

        row([("\(s.rides)", String(localized: "tras")), ("\(s.days)", String(localized: "dni w siodle")), ("\(s.movingSec / 3600)", String(localized: "godzin jazdy"))], y: 1245)
        months(s, in: CGRect(x: 90, y: 1405, width: W - 180, height: 130))

        var second: [(String, String)] = [(String(format: "%.0f° / %.0f°", s.leanLeft, s.leanRight), String(localized: "przechył L / P"))]
        if o.topSpeed, let f = s.fastest { second.append(("\(Int(f.maxSpeedKmh))", String(localized: "km/h maks."))) }
        if let g = s.favouriteGear { second.append(("\(g)", String(localized: "ulubiony bieg"))) }
        if let l = s.longest { second.append((String(format: "%.0f km", l.totalDistKm), String(localized: "najdłuższa trasa"))) }
        row(Array(second.prefix(4)), y: 1610)

        if o.song, let t = s.songs.first {
            text("♪  " + (t.artist.isEmpty ? t.title : "\(t.artist) — \(t.title)"), CGPoint(x: mid, y: 1760), 38, .semibold, UIColor(red: 0.35, green: 0.87, blue: 0.47, alpha: 1))
        }
        if o.watermark { text("SpinMyCan @mikomaks_", CGPoint(x: mid, y: 1845), 26, .medium, UIColor(white: 1, alpha: 0.4)) }
    }

    private static func row(_ items: [(String, String)], y: CGFloat) {
        let w = (size.width - 120) / CGFloat(max(1, items.count))
        for (i, t) in items.enumerated() {
            let x = 60 + w * (CGFloat(i) + 0.5)
            text(t.0, CGPoint(x: x, y: y), items.count > 3 ? 54 : 70, .heavy, maxWidth: w - 20)
            text(t.1, CGPoint(x: x, y: y + (items.count > 3 ? 66 : 84)), 28, .medium, UIColor(white: 1, alpha: 0.6), maxWidth: w - 16)
        }
    }

    private static func months(_ s: SeasonStats, in r: CGRect) {
        let top = max(1, s.kmPerMonth.max() ?? 1), w = r.width / 12
        let names = Calendar.current.veryShortStandaloneMonthSymbols
        for i in 0..<12 {
            let h = max(6, r.height * s.kmPerMonth[i] / top)
            (i == s.bestMonth ? accent : UIColor(white: 1, alpha: s.kmPerMonth[i] > 0 ? 0.35 : 0.12)).setFill()
            UIBezierPath(roundedRect: CGRect(x: r.minX + w * CGFloat(i) + 10, y: r.maxY - h, width: w - 20, height: h), cornerRadius: 8).fill()
            text(names[i], CGPoint(x: r.minX + w * (CGFloat(i) + 0.5), y: r.maxY + 8), 26, .bold, UIColor(white: 1, alpha: i == s.bestMonth ? 1 : 0.5))
        }
    }

    /// The roads on black, brighter where ridden more often. One far-away trip must not turn the
    /// rest into a dot: the frame fits what holds 97% of the points.
    private static func roads(_ runs: [RoadHeat.Run], in r: CGRect, _ ctx: CGContext) {
        let all = runs.flatMap(\.line)
        guard all.count > 1 else { return }
        func span(_ v: [Double]) -> (Double, Double) {
            let s = v.sorted(), cut = s.count > 200 ? Int(Double(s.count) * 0.015) : 0
            return (s[cut], s[s.count - 1 - cut])
        }
        let (la0, la1) = span(all.map(\.latitude)), (lo0, lo1) = span(all.map(\.longitude))
        let k = cos((la0 + la1) / 2 * .pi / 180)
        let scale = min(r.width / max(1e-4, (lo1 - lo0) * k), r.height / max(1e-4, la1 - la0))
        func p(_ c: CLLocationCoordinate2D) -> CGPoint {
            CGPoint(x: r.midX + (c.longitude - (lo0 + lo1) / 2) * k * scale, y: r.midY - (c.latitude - (la0 + la1) / 2) * scale)
        }
        ctx.saveGState()
        ctx.clip(to: r.insetBy(dx: -60, dy: -30))
        for glow in [true, false] {
            for run in runs {
                let path = UIBezierPath()
                path.move(to: p(run.line[0])); run.line.dropFirst().forEach { path.addLine(to: p($0)) }
                path.lineJoinStyle = .round; path.lineCapStyle = .round
                path.lineWidth = glow ? 16 : 3 + CGFloat(run.level) * 0.9
                HeatPalette.color(run.level).withAlphaComponent(glow ? 0.10 : 1).setStroke()
                path.stroke()
            }
        }
        ctx.restoreGState()
    }
}

struct YearPosterView: View {
    let stats: SeasonStats
    let lines: [[[CLLocationCoordinate2D]]]
    @Environment(\.dismiss) private var dismiss
    @State private var options = UserDefaults.standard.data(forKey: "yearPoster").flatMap { try? JSONDecoder().decode(YearPosterOptions.self, from: $0) } ?? YearPosterOptions()
    @State private var runs: [RoadHeat.Run]?
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Group {
                    if let image { Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12)).shadow(radius: 8) }
                    else { ProgressView().frame(maxHeight: .infinity) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).padding(16)
                Form {
                    Toggle("Prędkość maksymalna", isOn: $options.topSpeed)
                    Toggle("Piosenka sezonu", isOn: $options.song).disabled(stats.songs.isEmpty)
                    Toggle("Podpis SpinMyCan @mikomaks_", isOn: $options.watermark)
                }
                .tint(AppStyle.accent)
                .frame(height: 210)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Plakat sezonu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BackButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if let image, let png = image.pngData() {
                        ShareLink(item: PosterFile(png: png), preview: SharePreview(String(localized: "Plakat sezonu"), image: Image(uiImage: image)))
                    }
                }
            }
        }
        .task {
            let l = lines
            runs = await Task.detached { RoadHeat.compute(l) }.value
            draw()
        }
        .onChange(of: options) {
            UserDefaults.standard.set(try? JSONEncoder().encode(options), forKey: "yearPoster")
            draw()
        }
    }

    private func draw() { if let runs { image = YearPoster.render(stats, runs: runs, options: options) } }
}

private struct PosterFile: Transferable {
    let png: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.png }.suggestedFileName("SpinMyCan_sezon.png")
    }
}
