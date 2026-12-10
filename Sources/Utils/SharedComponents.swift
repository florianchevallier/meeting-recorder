import SwiftUI

// MARK: - Status Pill

/// A status as a colored dot + label in a tinted capsule (a status, so a tinted fill, not glass).
struct StatusPill: View {
    let color: Color
    let label: String
    var pulsing = false
    /// Tooltip when it should say more than the label.
    var help: String?

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "circle.fill")
                .imageScale(.small)
                .foregroundStyle(color)
                .symbolEffect(.pulse, options: .repeating, isActive: pulsing)
            Text(label)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.primary)
        .padding(.horizontal, Theme.Spacing.s)
        .padding(.vertical, Theme.Spacing.xs)
        .background(color.opacity(0.14), in: .capsule)
        .help(help ?? label)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Menu Banner

/// The button of a `MenuBanner`.
struct BannerAction {
    let title: String
    var systemImage: String?
    let perform: () -> Void
}

/// An inline message (error, job in progress): icon, title, optional detail, extra content
/// (progress bar…), one action button and, with `onDismiss`, a close button.
struct MenuBanner<Accessory: View>: View {
    let icon: String
    let tint: Color
    let title: String
    var detail: String?
    var action: BannerAction?
    var onDismiss: (() -> Void)?
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)

                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                accessory()

                if let action {
                    Button(action: action.perform) {
                        if let systemImage = action.systemImage {
                            Label(action.title, systemImage: systemImage)
                        } else {
                            Text(action.title)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            Spacer(minLength: 0)

            if let onDismiss {
                IconButton(icon: "xmark", help: L10n.menuBannerDismiss, action: onDismiss)
                    .padding(.top, -Theme.Spacing.xs)
                    .padding(.trailing, -Theme.Spacing.xs)
            }
        }
        .padding(Theme.Spacing.m)
        .background(.quaternary, in: .rect(cornerRadius: Theme.Radius.card))
    }
}

extension MenuBanner where Accessory == EmptyView {
    init(
        icon: String, tint: Color, title: String, detail: String? = nil, action: BannerAction? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.init(icon: icon, tint: tint, title: title, detail: detail, action: action, onDismiss: onDismiss) {
            EmptyView()
        }
    }
}

// MARK: - Icon Button

/// A borderless SF Symbol button with a 24 × 24 pt target; `help` is both tooltip and VoiceOver label.
struct IconButton: View {
    let icon: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.subheadline.weight(.medium))
                .frame(width: 24, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
        .accessibilityLabel(help)
    }
}
