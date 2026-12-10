import AppKit
import SwiftUI

/// Settings → AI assistants: how to plug Claude Code / Claude Desktop into `MeetingRecorder mcp`.
struct MCPSettingsTab: View {
    /// The running binary, so the command points at this copy of Meety (installed or debug build).
    private let executable = Bundle.main.executablePath ?? "/Applications/Meety.app/Contents/MacOS/MeetingRecorder"

    var body: some View {
        Form {
            Section(L10n.settingsMcpToolsTitle) {
                Text(L10n.settingsMcpToolsBody)
                Text(L10n.settingsMcpPrivacy).foregroundStyle(.secondary)
            }

            Section {
                CodeRow(text: MCPInstall.claudeCodeCommand(executable: executable))
            } header: {
                Text(L10n.settingsMcpClaudeCodeTitle)
            } footer: {
                Text(L10n.settingsMcpClaudeCodeSubtitle)
            }

            Section {
                CodeRow(text: MCPInstall.clientConfigJSON(executable: executable))
            } header: {
                Text(L10n.settingsMcpDesktopTitle)
            } footer: {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(L10n.settingsMcpDesktopSubtitle)
                    Text(L10n.settingsMcpNote)
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Selectable monospaced text, never wrapped (scrolls sideways), with a Copy button.
private struct CodeRow: View {
    let text: String
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            ScrollView(.horizontal) {
                Text(text)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .fixedSize()
            }
            .scrollIndicators(.automatic)
            Button(action: copy) {
                // Both labels laid out, one shown: the button keeps its width.
                ZStack {
                    Text(L10n.settingsMcpCopy).opacity(copied ? 0 : 1)
                    Text(L10n.settingsMcpCopied).opacity(copied ? 1 : 0)
                }
            }
            .accessibilityLabel(copied ? L10n.settingsMcpCopied : L10n.settingsMcpCopy)
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}
