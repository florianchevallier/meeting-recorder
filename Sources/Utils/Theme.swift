import SwiftUI

/// Design tokens shared by every window (popover, Library, live panel, Settings).
///
/// Text uses system text styles (`.body`, `.callout`, `.caption`…), never `.system(size:)`;
/// hierarchy comes from weight and `.primary` / `.secondary` / `.tertiary`. Component-specific
/// sizes stay in `Constants.UI`; these are the generic steps every layout picks from.
enum Theme {
    /// Paddings and stack spacings.
    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }

    /// Corner radii, by kind of surface.
    enum Radius {
        static let row: CGFloat = 8
        static let card: CGFloat = 12
    }
}

/// Semantic colors. Red is the only strong color (recording / live); the rest is the
/// system accent and the label hierarchy. Usable as `.foregroundStyle(.meetyRecording)` or `Color.meetyMe`.
extension ShapeStyle where Self == Color {
    static var meetyRecording: Color { .red }
    static var meetyMe: Color { .accentColor }
    static var meetyThem: Color { .teal }
    static var meetyWarning: Color { .orange }
}
