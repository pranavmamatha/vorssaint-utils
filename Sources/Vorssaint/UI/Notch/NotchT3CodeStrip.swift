// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct NotchT3CodeStrip: View {
    @ObservedObject var service: NotchService
    let geometry: NotchGeometry
    var capsuleSize: CGSize?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var edgeInset: CGFloat {
        max(10, geometry.compactActivityEdgeInset(boxHeight: 12, radius: 0))
    }

    var body: some View {
        if let status = service.t3CodeStatus {
            Group {
                if let capsuleSize {
                    Button { service.open(.t3Code) } label: {
                        inline(status)
                            .padding(.horizontal, 12)
                            .frame(width: capsuleSize.width, height: geometry.stripHeight)
                            .contentShape(Rectangle())
                    }
                } else if geometry.compactActivityUsesFooter {
                    Button { service.open(.t3Code) } label: {
                        inline(status)
                            .padding(.horizontal, 12)
                            .frame(width: geometry.compactActivitySize.width, height: geometry.compactActivityContentHeight)
                            .contentShape(Rectangle())
                    }
                    .padding(.top, geometry.compactActivityTopPadding)
                } else {
                    HStack(spacing: 0) {
                        T3CodeWordmark()
                            .padding(.leading, edgeInset)
                            .frame(width: geometry.compactActivityWingWidth, height: geometry.compactActivityContentHeight,
                                   alignment: .leading)
                            .clipped()
                        Color.clear.frame(width: geometry.compactActivityCameraGap)
                        Button { service.open(.t3Code) } label: {
                            reading(status)
                                .padding(.trailing, edgeInset)
                                .frame(width: geometry.compactActivityWingWidth, height: geometry.compactActivityContentHeight,
                                       alignment: .trailing)
                                .contentShape(Rectangle())
                        }
                    }
                    .frame(height: geometry.compactActivityContentHeight)
                    .padding(.horizontal, geometry.compactActivityHorizontalPadding)
                    .padding(.top, geometry.compactActivityTopPadding)
                }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("T3 Code")
            .accessibilityValue(status.label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { service.open(.t3Code) }
            .help("T3 Code · " + status.label)
        }
    }

    private func inline(_ status: T3CodeNotchStatus) -> some View {
        HStack(spacing: 8) {
            T3CodeWordmark()
            reading(status)
        }
    }

    private func reading(_ status: T3CodeNotchStatus) -> some View {
        let tint: Color = switch status.kind {
        case .question: .orange
        case .approval: .yellow
        case .running: .green
        case .waiting: .blue
        case .starting: .gray
        case .finished: status.run?.status == "completed" ? .green : .gray
        }
        return TimelineView(.periodic(from: .now, by: 1)) { context in
            let duration = status.run?.duration(at: context.date) ?? "—"
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    mark(status, tint: tint)
                    Text(status.label)
                    if duration != "—" { Text(duration).monospacedDigit() }
                }
                .fixedSize()
                HStack(spacing: 4) {
                    mark(status, tint: tint)
                    Text(duration == "—" ? status.label : duration).monospacedDigit()
                }
                .fixedSize()
                mark(status, tint: tint)
            }
            .font(.system(size: 10, weight: .medium))
            .lineLimit(1)
        }
    }

    private func mark(_ status: T3CodeNotchStatus, tint: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(tint)
                .frame(width: 6, height: 6)
                .shadow(color: tint.opacity(0.65), radius: 3)
            if status.kind == .running {
                if reduceMotion {
                    Image(systemName: "figure.run")
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 24)) { context in
                        runner(at: context.date)
                    }
                    .frame(width: 14, height: 14)
                }
            } else if status.run?.status == "completed", status.kind == .finished {
                Image(systemName: "checkmark").fontWeight(.bold)
            }
        }
        .foregroundStyle(tint)
        .fixedSize()
    }

    private func runner(at date: Date) -> some View {
        let stride = sin(date.timeIntervalSinceReferenceDate * 15)
        return Canvas { context, _ in
            let bounce = abs(stride)
            let hip = CGPoint(x: 6, y: 7.5 - bounce)
            let shoulder = CGPoint(x: 8, y: 4.5 - bounce)
            var body = Path()
            body.move(to: shoulder)
            body.addLine(to: hip)
            for direction in [-1.0, 1.0] {
                let swing = direction * stride
                let knee = CGPoint(x: 6.5 + swing * 3, y: 10 - max(0, swing))
                body.move(to: hip)
                body.addLine(to: knee)
                body.addLine(to: CGPoint(x: knee.x - 1 + swing * 2, y: knee.y + 2))
                body.move(to: shoulder)
                body.addLine(to: CGPoint(x: 7 + swing * 2.5, y: 6.5 - bounce))
                body.addLine(to: CGPoint(x: 8 + swing * 3, y: 5.5 - bounce))
            }
            context.stroke(body, with: .foreground, style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: 8, y: 1 - bounce, width: 2.7, height: 2.7)), with: .foreground)
        }
    }
}

struct T3CodeWordmark: View {
    var size: CGFloat = 11

    var body: some View {
        Text("T3")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(.white)
            .fixedSize()
            .accessibilityHidden(true)
    }
}
