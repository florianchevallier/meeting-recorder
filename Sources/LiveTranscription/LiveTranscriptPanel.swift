import Cocoa
import Observation
import SwiftUI

/// Floating, non-activating panel showing the live transcript. Created once;
/// opens itself when a live session starts, unless the user closed it by hand
/// (the popover's Transcript button always opens it). Clicking it never steals
/// focus from the meeting app.
@MainActor
final class LiveTranscriptPanelController: NSObject, NSWindowDelegate {

    private var panel: NSPanel?
    private var sessionTask: Task<Void, Never>?
    private let live: LiveTranscriptionCoordinator
    private let settings: SettingsStore
    /// Opens the settings window (the "unavailable" state links to it).
    private let onOpenSettings: () -> Void

    init(live: LiveTranscriptionCoordinator, settings: SettingsStore, onOpenSettings: @escaping () -> Void) {
        self.live = live
        self.settings = settings
        self.onOpenSettings = onOpenSettings
    }

    /// Shows the panel at the start of every live session, unless the user closed it.
    func start() {
        let live = self.live
        sessionTask = Task { [weak self] in
            for await count in Observations({ live.sessionCount }) where count > 0 {
                guard let self else { return }
                if !self.settings.livePanelClosedByUser { self.present() }
            }
        }
    }

    /// Explicit request (popover): always opens, and auto-opening resumes.
    func show() {
        settings.livePanelClosedByUser = false
        present()
    }

    /// Closing during a session means "not for meetings"; closing after one ended doesn't.
    func windowWillClose(_ notification: Notification) {
        if live.status != .idle { settings.livePanelClosedByUser = true }
    }

    /// Hidden in the title bar, but read by VoiceOver, Mission Control and the Window menu.
    private var panelTitle: String { live.meetingTitle ?? L10n.liveWindowTitle }

    private func present() {
        if let panel {
            panel.title = panelTitle
            panel.orderFrontRegardless()
            return
        }
        let panel = NSPanel(
            contentRect: NSRect(
                x: 0, y: 0, width: Constants.Live.panelInitialWidth, height: Constants.Live.panelInitialHeight),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = panelTitle
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isMovableByWindowBackground = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: Constants.Live.panelMinWidth, height: Constants.Live.panelMinHeight)
        panel.delegate = self

        // Glass is the window's sheet (title bar row, "Back to live"); the SwiftUI view paints an
        // almost opaque background under the text so it stays readable over a video call.
        let buttonsEnd =
            [NSWindow.ButtonType.closeButton, .zoomButton]
            .compactMap { panel.standardWindowButton($0)?.frame.maxX }.max() ?? 0
        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = Constants.Live.panelCornerRadius
        glass.contentView = NSHostingView(
            rootView: LiveTranscriptView(
                live: live, settings: settings, headerLeading: buttonsEnd + Theme.Spacing.m,
                openSettings: onOpenSettings))
        panel.contentView = glass

        if !panel.setFrameUsingName(Constants.Live.panelAutosaveName) {
            if let visible = NSScreen.main?.visibleFrame {
                // First open: along the right edge, out of the meeting's way.
                let margin = Constants.Live.panelScreenMargin
                panel.setFrameOrigin(
                    NSPoint(
                        x: visible.maxX - panel.frame.width - margin,
                        y: visible.maxY - panel.frame.height - margin))
            } else {
                panel.center()
            }
        }
        panel.setFrameAutosaveName(Constants.Live.panelAutosaveName)
        panel.orderFrontRegardless()
        self.panel = panel
    }
}

// MARK: - View

struct LiveTranscriptView: View {
    let live: LiveTranscriptionCoordinator
    let settings: SettingsStore
    /// Where the header starts: right of the window buttons.
    let headerLeading: CGFloat
    let openSettings: () -> Void

    /// Follow the tail: stays true until the user scrolls up, back to true at the bottom.
    @State private var following = true
    /// True while a trackpad gesture (or its momentum) moves the content.
    @State private var userScrolling = false
    @State private var copied = false
    @State private var copiedReset: Task<Void, Never>?

    private static let titleBarHeight: CGFloat = 30

    /// Copy only takes final text; volatile text alone leaves nothing to copy.
    private var hasFinals: Bool { live.transcript.segments.contains(where: \.isFinal) }

    var body: some View {
        // Full-size content: the header shares the title bar row with the window buttons,
        // and the transcript fades out as it scrolls under it.
        ZStack(alignment: .top) {
            readableBackground
            if live.transcript.isEmpty {
                placeholder.padding(.top, Self.titleBarHeight)
            } else {
                transcriptList
            }
            header
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: Constants.Live.panelMinWidth, minHeight: Constants.Live.panelMinHeight)
        .background { shortcuts }
    }

    /// Window background at ~92 %: light grey under black text in light mode, near black under
    /// white text in dark mode; a video behind barely shows through. The title bar stays glass.
    private var readableBackground: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: Self.titleBarHeight)
            Color(nsColor: .windowBackgroundColor)
                .opacity(0.92)
                .clipShape(
                    .rect(
                        bottomLeadingRadius: Constants.Live.panelCornerRadius,
                        bottomTrailingRadius: Constants.Live.panelCornerRadius))
        }
    }

    // MARK: Header (sits in the transparent title bar, right of the window buttons)

    private var header: some View {
        HStack(spacing: Theme.Spacing.s) {
            statusPill.fixedSize()
            if live.status != .idle, let title = live.meetingTitle {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(title)
            }
            Spacer(minLength: Theme.Spacing.s)
            if copied {
                Text(L10n.liveCopied)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }
            LiveLanguageMenu(live: live)
            Menu {
                Button(L10n.liveCopyAll) { copy(lastMinutes: nil) }
                ForEach(Constants.Live.copyWindowsMinutes, id: \.self) { minutes in
                    Button(L10n.liveCopyLastMinutes(minutes)) { copy(lastMinutes: minutes) }
                }
                Divider()
                Button(L10n.liveCopyMarkdown) { copyMarkdown() }
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .contentTransition(.symbolEffect(.replace))
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .fixedSize()
            .help(L10n.liveCopyHelp(Constants.Live.quickCopyMinutes))
            .accessibilityLabel(L10n.liveCopy)
            .disabled(!hasFinals)
        }
        .animation(.easeOut(duration: 0.2), value: copied)
        .padding(.leading, headerLeading)
        .padding(.trailing, Theme.Spacing.m)
        .frame(height: Self.titleBarHeight)
    }

    @ViewBuilder private var statusPill: some View {
        switch live.status {
        case .idle:
            StatusPill(color: .secondary, label: L10n.liveStatusIdle)
        case .preparing:
            StatusPill(color: .secondary, label: L10n.liveStatusPreparingShort, help: L10n.liveStatusPreparing)
        case .unavailable(let message, _):
            StatusPill(color: .meetyWarning, label: L10n.liveStatusUnavailable, help: message)
        case .running:
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let elapsed = live.sessionStart.map { context.date.timeIntervalSince($0) } ?? 0
                StatusPill(
                    color: .meetyRecording,
                    label: "\(L10n.liveStatusRunning) \(LiveTranscript.timestamp(elapsed))",
                    pulsing: true,
                    help: L10n.liveStatusRunningHelp)
            }
        }
    }

    @ViewBuilder private var placeholder: some View {
        VStack(spacing: Theme.Spacing.m) {
            switch live.status {
            case .preparing:
                ProgressView().controlSize(.small)
                placeholderText(L10n.liveStatusPreparing)
            case .unavailable(let message, let languageUnsupported):
                Image(systemName: "exclamationmark.triangle")
                    .font(.title)
                    .foregroundStyle(Color.meetyWarning)
                    .accessibilityHidden(true)
                placeholderText(message, style: .primary)
                Button(languageUnsupported ? L10n.liveChangeLanguage : L10n.liveOpenSettings, action: openSettings)
            case .idle:
                placeholderText(L10n.livePlaceholderIdle, style: .primary)
            case .running:
                Image(systemName: "waveform")
                    .font(.title)
                    .foregroundStyle(.secondary)
                    .symbolEffect(.variableColor.iterative)
                    .accessibilityHidden(true)
                placeholderText(L10n.livePlaceholderListening, style: .primary)
                placeholderText(L10n.livePlaceholderListeningCaption, font: .caption)
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func placeholderText(
        _ text: String, style: HierarchicalShapeStyle = .secondary, font: Font = .callout
    ) -> some View {
        Text(text)
            .font(font)
            .foregroundStyle(style)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 260)
    }

    // MARK: Transcript

    private var transcriptList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    let transcript = live.transcript
                    ForEach(Array(transcript.segments.enumerated()), id: \.element.id) { index, segment in
                        let turn = transcript.startsTurn(at: index)
                        LiveSegmentRow(
                            segment: segment, text: live.displayText(segment.text), startsTurn: turn,
                            fontSize: settings.liveTranscriptFontSize,
                            isMention: live.mentionedSegmentIDs.contains(segment.id)
                        )
                        .padding(.top, index == 0 ? 0 : (turn ? 14 : Theme.Spacing.xs))
                    }
                    Color.clear.frame(height: 1).id(Self.bottomID)
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.vertical, 10)
            }
            .contentMargins(.top, Self.titleBarHeight + 6, for: .scrollContent)
            .contentMargins(.top, Self.titleBarHeight, for: .scrollIndicators)
            // Opens on the newest line; short content stays at the top (no blank above it).
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.top, for: .alignment)
            // Room for "Back to live" so it never covers the last line.
            .contentMargins(.bottom, following ? 0 : Self.jumpPillClearance, for: .scrollContent)
            .defaultScrollAnchor(following ? .bottom : nil, for: .sizeChanges)
            .mask {
                VStack(spacing: 0) {
                    Color.clear.frame(height: Self.titleBarHeight - 6)
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 18)
                    Color.black
                }
            }
            .onScrollPhaseChange { _, phase in
                userScrolling = phase == .interacting || phase == .decelerating
            }
            .onScrollGeometryChange(for: LiveFollowTail.Metrics.self) {
                LiveFollowTail.Metrics(
                    offset: $0.contentOffset.y, contentHeight: $0.contentSize.height,
                    containerHeight: $0.containerSize.height)
            } action: { old, new in
                following = LiveFollowTail.following(following, from: old, to: new, userScrolling: userScrolling)
            }
            .onChange(of: live.transcript.segments.last?.id) {
                guard following else { return }
                // After this update is laid out, pin the tail (no animation: it would lag the text).
                Task { @MainActor in
                    await Task.yield()
                    proxy.scrollTo(Self.bottomID, anchor: .bottom)
                }
            }
            .overlay(alignment: .bottom) {
                VStack {
                    if !following {
                        Button {
                            following = true
                            withAnimation(.smooth) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                        } label: {
                            Label(L10n.liveJumpToLatest, systemImage: "arrow.down")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, Theme.Spacing.m)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .padding(.bottom, Theme.Spacing.m)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                }
                .animation(.snappy, value: following)
            }
        }
    }

    private static let bottomID = "bottom"
    private static let jumpPillClearance: CGFloat = 44

    // MARK: Keyboard (⌘⇧C, ⌘+, ⌘−; ⌘C stays the selection's copy)

    private var shortcuts: some View {
        Group {
            Button("") { copy(lastMinutes: Constants.Live.quickCopyMinutes) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(!hasFinals)
            Button("") { resizeText(by: 1) }.keyboardShortcut("+")
            Button("") { resizeText(by: 1) }.keyboardShortcut("=")
            Button("") { resizeText(by: -1) }.keyboardShortcut("-")
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func resizeText(by step: Double) {
        let size = settings.liveTranscriptFontSize + step
        settings.liveTranscriptFontSize = min(max(size, Constants.Live.minFontSize), Constants.Live.maxFontSize)
    }

    private func copy(lastMinutes: Int?) {
        setPasteboard(live.transcript.plainText(lastMinutes: lastMinutes))
    }

    private func copyMarkdown() {
        setPasteboard(live.transcript.markdown)
    }

    private func setPasteboard(_ text: String) {
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = true
        copiedReset?.cancel()
        copiedReset = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}
