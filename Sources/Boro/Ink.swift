// MARK: feat/ink
// The flat look of the open boro, picked from the mockups in build/design/open-notch (56, 59, 60, 61):
// a black pane, white and grey ink, cards without outlines, one white button for the main thing to do.
// Home is a row of cards over one line of shortcuts; Apps, Tasks and Clipboard are two sides, a short
// list on the left and the picked thing in a card on the right.
//
// These are the parts those pages share. They take their colours from the Theme, so White Matte
// gets the same design in dark ink on a light pane.

import AppKit
import SwiftUI

extension Theme {
    /// Words and numbers.
    var ink: Color { dark ? Color.white.opacity(0.95) : Color(white: 0.07) }
    /// What says what a thing is: names of cards, second lines.
    var ink2: Color { dark ? Color.white.opacity(0.55) : Color.black.opacity(0.56) }
    /// The quietest: small signs, counts, hints.
    var ink3: Color { dark ? Color.white.opacity(0.32) : Color.black.opacity(0.34) }
    var hair: Color { dark ? Color.white.opacity(0.1) : Color.black.opacity(0.09) }
    /// A card, a field.
    var fill: Color { dark ? Color.white.opacity(0.06) : Color.black.opacity(0.045) }
    /// The row or tile that is picked, and a key drawn small.
    var select: Color { dark ? Color.white.opacity(0.11) : Color.black.opacity(0.08) }
    /// The pane is one flat colour (the classic skin). The other skins keep their own colour and blur.
    var flat: Bool { skin == .classic }
}

enum Ink {
    static let radius: CGFloat = 14
    /// The list on the left of a two-sided page.
    static let side: CGFloat = 178
}

/// A card: one quiet fill, no outline.
struct InkCard<Content: View>: View {
    let theme: Theme
    var pad: CGFloat = 14
    var radius: CGFloat = Ink.radius
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(pad)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(theme.fill))
    }
}

/// The main thing to do on a page: white, with dark words. One per page.
struct InkButton: View {
    let theme: Theme
    let title: String
    var height: CGFloat = 26
    var verbatim = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim ? title : L(title)).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.accentText)
                .padding(.horizontal, 13).frame(height: height)
                .background(Capsule().fill(theme.accentFill))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .fixedSize()
    }
}

/// Everything else you can do: a word, grey until the pointer is on it.
struct InkGhost: View {
    let theme: Theme
    let title: String
    var symbol: String? = nil
    var tint: Color? = nil
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11)) }
                Text(L(title)).font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(tint ?? (hover ? theme.ink : theme.ink2))
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .fixedSize()
    }
}

/// A key on the keyboard, drawn small beside what it does.
struct KeyCap: View {
    let theme: Theme
    let text: String

    var body: some View {
        Text(verbatim: text).font(.system(size: 10, weight: .medium)).foregroundStyle(theme.ink2)
            .padding(.horizontal, 5).frame(minWidth: 18).frame(height: 18)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(theme.select))
            .fixedSize()
            .accessibilityHidden(true)
    }
}

struct InkHair: View {
    let theme: Theme
    var vertical = false
    var body: some View { Rectangle().fill(theme.hair).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1) }
}

/// One line in the list on the left: a small sign, a name, and a word or count at the end.
struct InkSideRow<Trailing: View>: View {
    let theme: Theme
    let title: String
    var symbol: String? = nil
    var selected = false
    var height: CGFloat = 30
    var verbatim = false
    var dim = false
    var pulse = false
    let action: () -> Void
    @ViewBuilder let trailing: () -> Trailing
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 11.5)).foregroundStyle(selected ? theme.ink : theme.ink2)
                        .symbolEffect(.pulse, options: .repeating, isActive: pulse)
                        .frame(width: 16)
                }
                Text(verbatim ? title : L(title)).font(.system(size: 12.5, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected || hover ? theme.ink : (dim ? theme.ink3 : theme.ink2)).lineLimit(1)
                Spacer(minLength: 4)
                trailing()
            }
            .padding(.horizontal, 9).frame(height: height)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? theme.select : (hover ? theme.fill : Color.clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

extension InkSideRow where Trailing == InkCount {
    /// A row that ends in a word or a count.
    init(theme: Theme, title: String, detail: String = "", symbol: String? = nil, selected: Bool = false, height: CGFloat = 30,
         verbatim: Bool = false, dim: Bool = false, pulse: Bool = false, action: @escaping () -> Void) {
        self.init(theme: theme, title: title, symbol: symbol, selected: selected, height: height, verbatim: verbatim, dim: dim, pulse: pulse,
                  action: action) { InkCount(theme: theme, text: detail) }
    }
}

struct InkCount: View {
    let theme: Theme
    let text: String
    var body: some View {
        if !text.isEmpty { Text(verbatim: text).font(.system(size: 11).monospacedDigit()).foregroundStyle(theme.ink3).lineLimit(1) }
    }
}

/// Two sides: a short list on the left, the picked thing in a card on the right.
struct InkSplit<Left: View, Right: View>: View {
    let theme: Theme
    var side: CGFloat = Ink.side
    var pad: CGFloat = 14
    @ViewBuilder let left: () -> Left
    @ViewBuilder let right: () -> Right

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            left().frame(width: side).frame(maxHeight: .infinity, alignment: .top)
            InkCard(theme: theme, pad: pad, content: right)
        }
    }
}

/// A field to type in. No outline: the caret says it is ready.
struct InkField<Trailing: View>: View {
    let theme: Theme
    let placeholder: String
    @Binding var text: String
    var symbol = "magnifyingglass"
    var height: CGFloat = 32
    var focus: FocusState<Bool>.Binding?
    var onSubmit: () -> Void = {}
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(theme.ink2)
            field
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(theme.ink3) }
                    .buttonStyle(.plain).accessibilityLabel("Clear")
            }
            trailing()
        }
        .padding(.horizontal, 11).frame(height: height)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.fill))
    }

    @ViewBuilder private var field: some View {
        let f = TextField(L(placeholder), text: $text).textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(theme.ink).onSubmit(onSubmit)
        if let focus { f.focused(focus) } else { f }
    }
}

extension InkField where Trailing == EmptyView {
    init(theme: Theme, placeholder: String, text: Binding<String>, symbol: String = "magnifyingglass", height: CGFloat = 32,
         focus: FocusState<Bool>.Binding? = nil, onSubmit: @escaping () -> Void = {}) {
        self.init(theme: theme, placeholder: placeholder, text: text, symbol: symbol, height: height, focus: focus, onSubmit: onSubmit) { EmptyView() }
    }
}

/// The line at the bottom of a page: a hairline, then what you can do.
struct InkActionLine<Left: View, Right: View>: View {
    let theme: Theme
    var height: CGFloat = 38
    @ViewBuilder let left: () -> Left
    @ViewBuilder let right: () -> Right

    var body: some View {
        VStack(spacing: 0) {
            InkHair(theme: theme)
            HStack(spacing: 14) {
                left()
                Spacer(minLength: 0)
                right()
            }
            .frame(height: height)
        }
    }
}

/// The top of a Home card: its name in small grey, and a small grey sign in the corner.
struct InkCardLabel<Corner: View>: View {
    let theme: Theme
    let title: String
    var verbatim = false
    @ViewBuilder let corner: () -> Corner

    var body: some View {
        HStack(spacing: 4) {
            Text(verbatim ? title : L(title)).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.ink2).lineLimit(1)
            Spacer(minLength: 0)
            corner()
        }
        .frame(height: 16)
    }
}

extension InkCardLabel where Corner == InkSign {
    init(theme: Theme, title: String, symbol: String, verbatim: Bool = false) {
        self.init(theme: theme, title: title, verbatim: verbatim) { InkSign(theme: theme, symbol: symbol) }
    }
}

struct InkSign: View {
    let theme: Theme
    let symbol: String
    var body: some View { Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(theme.ink3) }
}

/// The bottom of a Home card: the number, then one line under it.
struct InkFigure: View {
    let theme: Theme
    let value: String
    var unit = ""
    let line: String
    var size: CGFloat = 27

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: value).font(.system(size: size).monospacedDigit()).tracking(-size * 0.03).foregroundStyle(theme.ink)
                    .lineLimit(1).minimumScaleFactor(0.55).contentTransition(.numericText())
                if !unit.isEmpty { Text(verbatim: unit).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.ink2).lineLimit(1) }
            }
            Text(verbatim: line).font(.system(size: 11.5)).foregroundStyle(theme.ink2).lineLimit(1).minimumScaleFactor(0.85)
        }
    }
}

/// A small round control inside a card (pause, reset).
struct InkMini: View {
    let theme: Theme
    let symbol: String
    let help: String
    var filled = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(filled ? theme.accentText : (hover ? theme.ink : theme.ink2))
                .frame(width: 20, height: 20)
                .background(Circle().fill(filled ? theme.accentFill : theme.select))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { hover = $0 }
        .help(L(help))
        .accessibilityLabel(L(help))
    }
}
