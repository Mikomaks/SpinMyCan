// HomeWidget.swift
// Home-screen widget: small = mileage, medium = the last ride on a map.
// The app prepares everything (WidgetFeed.swift); the widget only reads it.

import SwiftUI
import UIKit
import WidgetKit

struct HomeEntry: TimelineEntry {
    let date: Date
    var data: WidgetData?
    var light: UIImage?, dark: UIImage?
}

struct HomeProvider: TimelineProvider {
    private func entry(sample: Bool) -> HomeEntry {
        func image(_ dark: Bool) -> UIImage? { WidgetData.mapURL(dark: dark).flatMap { UIImage(contentsOfFile: $0.path) } }
        let data = WidgetData.load() ?? (sample ? WidgetData(odometerKm: 12_480, seasonKm: 5230, seasonRides: 41) : nil)
        return HomeEntry(date: Date(), data: data, light: image(false), dark: image(true))
    }
    func placeholder(in context: Context) -> HomeEntry { entry(sample: true) }
    func getSnapshot(in context: Context, completion: @escaping (HomeEntry) -> Void) { completion(entry(sample: true)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<HomeEntry>) -> Void) {
        completion(Timeline(entries: [entry(sample: false)], policy: .never))      // the app says when there is something new
    }
}

struct HomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetData.kind, provider: HomeProvider()) { HomeWidgetView(entry: $0) }
            .configurationDisplayName("Motocykl")
            .description("Przebieg i ostatnia trasa.")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}

struct HomeWidgetView: View {
    let entry: HomeEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme

    private static let red = Color(red: 0.90, green: 0.12, blue: 0.16)

    var body: some View {
        Group {
            if let d = entry.data {
                if family == .systemSmall { mileage(d) } else { lastRide(d) }
            } else {
                Text("Otwórz SpinMyCan, a tu pojawi się przebieg i ostatnia trasa.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
            }
        }
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    private func mileage(_ d: WidgetData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: "motorcycle.fill").font(.system(size: 20, weight: .bold)).foregroundStyle(Self.red).widgetAccentable()
            Spacer(minLength: 4)
            big(d.odometerKm ?? d.seasonKm)
            Text(d.odometerKm != nil ? "przebieg, km" : "km w tym sezonie").font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            if d.odometerKm != nil { row("calendar", Text("\(d.seasonKm) km w sezonie")) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(16)
    }

    private func big(_ n: Int) -> some View {
        Text(n, format: .number).font(.system(size: 34, weight: .heavy, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
    }

    private func row(_ icon: String, _ text: Text) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(Self.red).frame(width: 14)
            text.font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    @ViewBuilder private func lastRide(_ d: WidgetData) -> some View {
        if let r = d.ride {
            VStack(spacing: 0) {
                Color(.secondarySystemBackground)
                    .overlay {
                        if let img = scheme == .dark ? entry.dark : entry.light {
                            Image(uiImage: img).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill()
                        }
                    }
                    .clipped()
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.title).font(.system(size: 15, weight: .bold, design: .rounded)).lineLimit(1)
                        Text(r.date, format: .dateTime.day().month(.wide)).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    stat("\(Int(r.km.rounded()))", "km")
                    stat(r.minutes >= 60 ? "\(r.minutes / 60):" + String(format: "%02d", r.minutes % 60) : "\(r.minutes)", r.minutes >= 60 ? "h" : "min")
                    if r.maxLean > 0 { stat("\(r.maxLean)°", "max") }
                }
                .padding(.horizontal, 16).padding(.top, 7).padding(.bottom, 11)
            }
        } else {
            mileage(d)
        }
    }

    private func stat(_ value: String, _ unit: String) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 2) {
            Text(value).font(.system(size: 17, weight: .heavy, design: .rounded))
            Text(verbatim: unit).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
        }
        .fixedSize()
    }
}
