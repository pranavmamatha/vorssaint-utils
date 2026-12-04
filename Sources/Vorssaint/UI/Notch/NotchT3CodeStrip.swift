// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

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
                        reading(status)
                            .frame(width: capsuleSize.width, height: geometry.stripHeight)
                            .contentShape(Rectangle())
                    }
                } else if geometry.compactActivityUsesFooter {
                    Button { service.open(.t3Code) } label: {
                        reading(status)
                            .frame(width: geometry.compactActivitySize.width, height: geometry.compactActivityContentHeight)
                            .contentShape(Rectangle())
                    }
                    .padding(.top, geometry.compactActivityTopPadding)
                } else {
                    HStack(spacing: 0) {
                        Image(systemName: NotchModule.t3Code.symbol)
                            .font(.system(size: 11, weight: .medium))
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
        let tint: Color = switch status {
        case .question: .orange
        case .approval: .yellow
        case .running: .green
        case .waiting: .blue
        case .starting, .queued: .gray
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                light(tint)
                Text(status.label)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
            }
            light(tint)
        }
    }

    private func light(_ tint: Color) -> some View {
        Circle()
            .fill(tint)
            .frame(width: 6, height: 6)
            .shadow(color: tint.opacity(0.65), radius: 3)
    }
}
