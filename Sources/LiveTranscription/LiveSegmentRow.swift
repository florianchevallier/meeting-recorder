import SwiftUI

/// One transcript segment: speaker bar, label + time at a turn start, text (volatile dimmed).
struct LiveSegmentRow: View {
    let segment: LiveTranscript.Segment
    /// `segment.text` respelled for display (`LiveTranscriptionCoordinator.displayText`).
    let text: String
    let startsTurn: Bool
    let fontSize: Double
    /// The others said the user's name here.
    var isMention = false

    private var tint: Color { segment.speaker == .me ? .meetyMe : .meetyThem }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if startsTurn {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    // The bar carries the speaker color; teal text is too pale on a light background.
                    Text(segment.speaker.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(LiveTranscript.timestamp(segment.start))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Text(text)
                .font(.system(size: fontSize))
                .lineSpacing(4)
                .foregroundStyle(.primary.opacity(segment.isFinal ? 1 : 0.55))
                .animation(.easeOut(duration: 0.2), value: segment.isFinal)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    isMention ? Color.meetyWarning.opacity(0.18) : .clear,
                    in: RoundedRectangle(cornerRadius: Theme.Spacing.xs))
        }
        .padding(.leading, 2 + Theme.Spacing.s)
        // In background, the bar takes the text's height (alone in a lazy stack it would be 10 pt).
        .background(alignment: .leading) {
            Rectangle().fill(tint).frame(width: 2)
        }
        .frame(maxWidth: Constants.Live.textMaxWidth, alignment: .leading)
        // Unlabelled continuation rows still tell VoiceOver who speaks.
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(segment.speaker.label), \(text)")
        .accessibilityValue(isMention ? L10n.liveMentionAccessibility : "")
    }
}
