// RideLiveActivity.swift
// Wygląd Live Activity jazdy: Dynamic Island (zwinięta, rozwinięta, minimalna)
// i baner na ekranie blokady. Dane przychodzą z apki (RideLiveActivityManager).

import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RideWidgetBundle: WidgetBundle {
    var body: some Widget {
        RideLiveActivity()
        HomeWidget()
    }
}

// MARK: — Pomocnicze teksty

private extension RideActivityAttributes.ContentState {
    var gearText: String {
        guard let gear else { return "–" }
        return gear == 0 ? "N" : "\(gear)"
    }
    var gearColor: Color { gear == 0 ? Tacho.green : .white }
    var leanText: String {
        leanDeg == 0 ? "0°" : "\(abs(leanDeg))° \(leanDeg < 0 ? "L" : String(localized: "P"))"
    }
    var coolantColor: Color {
        guard let c = coolantC else { return .secondary }
        return c >= 115 ? Tacho.red : (c < 50 ? .cyan : .white)
    }
}

private struct StatusDot: View {
    let on: Bool
    let label: LocalizedStringKey
    var body: some View {
        HStack(spacing: 3) {
            Circle().fill(on ? Tacho.green : Color.gray.opacity(0.6)).frame(width: 6, height: 6)
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(on ? .white : .secondary)
        }
    }
}

private struct Stat: View {
    let value: String
    let label: LocalizedStringKey
    var color: Color = .white
    var body: some View {
        VStack(spacing: 0) {
            Text(value)
                .font(.system(.body, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: — Live Activity

struct RideLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RideActivityAttributes.self) { context in
            LockScreenView(state: context.state)
                .activityBackgroundTint(Tacho.bg)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        TachoLogo(rpm: s.rpm).frame(width: 34, height: 34)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(s.gearText)
                                .font(.system(size: 26, weight: .heavy, design: .rounded))
                                .foregroundStyle(s.gearColor)
                            Text("BIEG").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(s.speedKmh)")
                            .font(.system(size: 30, weight: .heavy, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText())
                        Text("km/h").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Stat(value: s.rpm.map { "\($0)" } ?? "–", label: "OBR/MIN")
                        Stat(value: s.coolantC.map { "\($0)°C" } ?? "–", label: "PŁYN", color: s.coolantColor)
                        Stat(value: s.leanText, label: "PRZECHYŁ")
                        Stat(value: "\(s.maxLeft)° / \(s.maxRight)°", label: "MAX L / P")
                    }
                    HStack(spacing: 12) {
                        StatusDot(on: s.dashConnected, label: "DESKA")
                        StatusDot(on: s.canConnected, label: "CAN")
                    }
                    .padding(.top, 2)
                }
            } compactLeading: {
                TachoLogo(rpm: s.rpm).frame(width: 22, height: 22)
            } compactTrailing: {
                Text("\(s.speedKmh)")
                    .font(.system(.body, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(Tacho.needle)
                    .contentTransition(.numericText())
            } minimal: {
                TachoLogo(rpm: s.rpm).frame(width: 20, height: 20)
            }
            .keylineTint(Tacho.needle)
        }
    }
}

private struct LockScreenView: View {
    let state: RideActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 14) {
            TachoLogo(rpm: state.rpm).frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(state.speedKmh)")
                        .font(.system(size: 34, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                    Text("km/h").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    StatusDot(on: state.dashConnected, label: "DESKA")
                    StatusDot(on: state.canConnected, label: "CAN")
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                Stat(value: state.gearText, label: "BIEG", color: state.gearColor)
                Stat(value: state.coolantC.map { "\($0)°" } ?? "–", label: "PŁYN", color: state.coolantColor)
                Stat(value: "\(state.maxLeft)/\(state.maxRight)", label: "MAX °")
            }
            .frame(maxWidth: 170)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
