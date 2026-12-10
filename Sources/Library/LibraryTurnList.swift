import SwiftUI

/// The turns of a transcript, scrolled to the current search match; a timestamp click plays from there.
struct LibraryTurnList: View {
    let turns: [LibraryTurn]
    let words: [String]
    let selfName: String?
    let audio: URL
    let player: LibraryPlayer
    let currentMatch: Int?

    var body: some View {
        // Each turn's playback highlight reads `player.time` itself: only those rows redraw while playing.
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    ForEach(turns) { turn in
                        TurnRow(
                            turn: turn, selfName: selfName, words: words,  // Turn ids are their indices.
                            end: turn.id + 1 < turns.count ? turns[turn.id + 1].start : nil, audio: audio,
                            player: player,
                            isCurrentMatch: turn.id == currentMatch
                        ) { start in
                            player.load(audio)
                            player.play(from: start)
                        }
                        .id(turn.id)
                    }
                }
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Spacing.l)
                .padding(.horizontal, Theme.Spacing.xl)
            }
            .onChange(of: currentMatch, initial: true) {
                guard let currentMatch else { return }
                withAnimation { proxy.scrollTo(currentMatch, anchor: .center) }
            }
        }
    }
}

/// Spinner + "42 %" in a fixed width, so the toolbar doesn't move as the number changes.
struct TranscriptionProgressBadge: View {
    let percent: Int?

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            ProgressView().controlSize(.small)
            Text(verbatim: percent.map { "\($0) %" } ?? "")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .leading)
        }
        .help(L10n.calendarTranscriptionPending)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.calendarTranscriptionPending)
        .accessibilityValue(percent.map { "\($0) %" } ?? "")
    }
}
