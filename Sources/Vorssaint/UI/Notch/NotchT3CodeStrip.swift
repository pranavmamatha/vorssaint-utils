// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

struct NotchT3CodeStrip: View {
    @ObservedObject var service: NotchService
    let geometry: NotchGeometry
    var capsuleSize: CGSize?

    var body: some View {
        if let status = service.t3CodeStatus {
            Group {
                if let capsuleSize {
                    Button { service.open(.t3Code) } label: {
                        HStack(spacing: 5) { T3CodeLogo(); reading(status) }
                            .frame(width: capsuleSize.width, height: geometry.stripHeight)
                            .contentShape(Rectangle())
                    }
                } else if geometry.compactActivityUsesFooter {
                    Button { service.open(.t3Code) } label: {
                        HStack(spacing: 5) { T3CodeLogo(); reading(status) }
                            .frame(width: geometry.compactActivitySize.width, height: geometry.compactActivityContentHeight)
                            .contentShape(Rectangle())
                    }
                    .padding(.top, geometry.compactActivityTopPadding)
                } else {
                    HStack(spacing: 0) {
                        T3CodeLogo()
                            .frame(width: geometry.compactActivityWingWidth, height: geometry.compactActivityContentHeight)
                            .clipped()
                        Color.clear.frame(width: geometry.compactActivityCameraGap)
                        Button { service.open(.t3Code) } label: {
                            reading(status)
                                .frame(width: geometry.compactActivityWingWidth, height: geometry.compactActivityContentHeight)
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

    private func reading(_ status: T3CodeNotchStatus) -> some View {
        let tint: Color = switch status.kind {
        case .question: .orange
        case .approval: .yellow
        case .running: .green
        case .waiting: .blue
        case .starting, .queued: .gray
        case .finished: status.run?.status == "completed" ? .green : .gray
        }
        return TimelineView(.periodic(from: .now, by: 1)) { context in
            let duration = status.run?.duration(at: context.date) ?? "—"
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    light(tint)
                    Text(status.label)
                    if duration != "—" { Text(duration).monospacedDigit() }
                }
                .fixedSize()
                HStack(spacing: 4) {
                    light(tint)
                    Text(duration == "—" ? status.label : duration).monospacedDigit()
                }
                .fixedSize()
                light(tint)
            }
            .font(.system(size: 10, weight: .medium))
            .lineLimit(1)
        }
    }

    private func light(_ tint: Color) -> some View {
        Circle()
            .fill(tint)
            .frame(width: 6, height: 6)
            .shadow(color: tint.opacity(0.65), radius: 3)
    }
}


struct T3CodeLogo: View {
    var size: CGFloat = 15

    var body: some View {
        Group {
            if let app = NotchT3CodeView.installedApp {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().scaledToFit()
            } else {
                Image(systemName: NotchModule.t3Code.symbol).resizable().scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
