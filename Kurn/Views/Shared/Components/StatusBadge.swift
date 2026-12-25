//
//  StatusBadge.swift
//  Kurn
//
//  The transcription status pill.
//

import KurnCore
import SwiftUI

/// Small colored pill showing a transcription status (dot/symbol + label).
struct StatusBadge: View {
    let status: TranscriptionStatus
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if let label {
            HStack(spacing: 4) {
                if differentiateWithoutColor {
                    Image(systemName: symbolName)
                        .font(Theme.caption2Emphasized)
                        .accessibilityHidden(true)
                } else {
                    Circle()
                        .fill(color)
                        .frame(width: 5, height: 5)
                        .accessibilityHidden(true)
                }
                Text(label)
                    .font(Theme.caption2Emphasized)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(color.opacity(contrast == .increased ? 0.10 : 0.12), in: Capsule())
            .overlay {
                if contrast == .increased {
                    Capsule().strokeBorder(color.opacity(0.75), lineWidth: 1)
                }
            }
            .foregroundStyle(color)
        }
    }

    private var symbolName: String {
        switch status {
        case .none: return "circle.dashed"
        case .inProgress: return "waveform"
        case .pending: return "clock.fill"
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private var label: String? {
        switch status {
        case .none: return NSLocalizedString("status.todo", comment: "To transcribe")
        case .inProgress: return NSLocalizedString("status.in_progress", comment: "")
        case .pending: return NSLocalizedString("status.pending", comment: "Queued to resume")
        case .done: return NSLocalizedString("status.done", comment: "")
        case .failed: return NSLocalizedString("status.failed", comment: "")
        }
    }

    private var color: Color {
        switch status {
        case .none: return Theme.textSecondary
        case .inProgress, .pending: return Theme.warning
        case .done: return Theme.success
        case .failed: return Theme.destructive
        }
    }
}
