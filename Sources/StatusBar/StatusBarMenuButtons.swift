import SwiftUI

// MARK: - Record Button

/// The red disc of the popover's now row: record, or stop while recording; hovering only lightens it.
struct RecordButton: View {
    let isRecording: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    var body: some View {
        // A filled disc, not tinted glass: `.glassProminent` / `.glassEffect(.tint)` render grey
        // in the menu bar popover.
        Button(action: action) {
            Image(systemName: isRecording ? "stop.fill" : "circle.fill")
                .font(.callout.weight(.bold))
                .imageScale(isRecording ? .medium : .small)
                .foregroundStyle(.white)
                .contentTransition(.opacity)
                .frame(width: Constants.UI.menuRecordButtonSize, height: Constants.UI.menuRecordButtonSize)
                .background(isEnabled ? Color.meetyRecording : Color.secondary, in: .circle)
                .brightness(isHovering && isEnabled ? 0.08 : 0)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(isRecording ? L10n.recordStop : L10n.recordStart)
        .accessibilityLabel(isRecording ? L10n.recordStop : L10n.recordStart)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovering)
    }
}
