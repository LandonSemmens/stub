import SwiftUI

enum Theme {
    static let ground = Color(hex: 0x141B23)
    static let panel = Color(hex: 0x1D2731)
    static let raised = Color(hex: 0x283440)
    static let line = Color(hex: 0x33414F)
    static let ink = Color(hex: 0xEDF2F6)
    static let mute = Color(hex: 0x9DACBA)
    static let blue = Color(hex: 0x5AA5FF)
    static let amber = Color(hex: 0xEDB95E)
    /// Text and icons on blue.
    static let onBlue = Color(hex: 0x0C1620)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension Font {
    enum FigureWeight: String { case regular = "Regular", medium = "Medium", semibold = "SemiBold", bold = "Bold" }

    /// Public Sans, the typeface made for US government forms. Used for money and headings.
    static func figure(_ style: TextStyle, _ weight: FigureWeight = .semibold) -> Font {
        let size: CGFloat = switch style {
        case .largeTitle: 30
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        default: 12
        }
        return .custom("PublicSans-\(weight.rawValue)", size: size, relativeTo: style)
    }

    /// Default text size in the app.
    static let base = Font.figure(.subheadline, .regular)
    static let amount = Font.custom("PublicSans-Bold", size: 60, relativeTo: .largeTitle)
    static let total = Font.custom("PublicSans-Bold", size: 42, relativeTo: .largeTitle)
}

/// The amount, filled with blue by the share that counts. The app's one flourish.
struct AmountFigure: View {
    let cents: Int
    let counts: Int
    var dim = false

    private var share: CGFloat { cents > 0 ? min(1, CGFloat(counts) / CGFloat(cents)) : 0 }

    var body: some View {
        let text = Text(Money.text(cents)).font(.amount).monospacedDigit().lineLimit(1).minimumScaleFactor(0.4)
        text.foregroundStyle(dim ? Theme.mute.opacity(0.6) : Theme.mute)
            .overlay {
                text.foregroundStyle(Theme.blue).mask(alignment: .leading) {
                    Rectangle().scaleEffect(x: share, y: 1, anchor: .leading)
                }
            }
            .animation(.snappy, value: share)
            .accessibilityElement()
            .accessibilityLabel("\(Money.text(cents)). \(Money.text(counts)) counts.")
    }
}

/// A tappable choice. Blue when it's the current one.
struct Chip: View {
    let title: String
    var on = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.figure(.subheadline, .medium))
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 15)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .foregroundStyle(on ? Theme.onBlue : Theme.ink)
                .background(on ? Theme.blue : Theme.raised, in: .rect(cornerRadius: 22))
        }
        .buttonStyle(Pressed())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Pressed: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// The one main action on a screen.
struct MainButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.figure(.headline))
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(Theme.onBlue)
            .background(Theme.blue, in: .rect(cornerRadius: 14))
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
    }
}

/// Lays children out left to right and wraps to the next line.
struct Wrap: Layout {
    var gap: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = place(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? r.size.width, height: r.size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let r = place(subviews, width: bounds.width)
        for (i, f) in r.frames.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }

    private func place(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            var size = s.sizeThatFits(.unspecified)
            if size.width > width { size = s.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + size.width > width { x = 0; y += rowHeight + gap; rowHeight = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + gap
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - gap)
        }
        return (frames, CGSize(width: widest, height: y + rowHeight))
    }
}

/// A row's name, a quiet second line, and money on the right.
struct MoneyRow: View {
    let title: String
    var detail = ""
    let cents: Int
    var of: Int?
    var warn = false

    var body: some View {
        HStack(spacing: 12) {
            if warn {
                Image(systemName: "exclamationmark.circle").font(.system(size: 20)).foregroundStyle(Theme.amber).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Theme.ink).lineLimit(2)
                if !detail.isEmpty { Text(detail).font(.figure(.footnote, .regular)).foregroundStyle(Theme.mute) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Money.text(cents)).font(.figure(.subheadline)).monospacedDigit().foregroundStyle(Theme.ink)
                if let of { Text("of \(Money.text(of))").font(.figure(.footnote, .regular)).monospacedDigit().foregroundStyle(Theme.mute) }
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Lists on the slate ground with quiet full-width dividers.
    func slateList() -> some View {
        listStyle(.plain).scrollContentBackground(.hidden).background(Theme.ground)
            .environment(\.defaultMinListRowHeight, 1)
    }

    func slateRow() -> some View {
        listRowBackground(Color.clear).listRowSeparatorTint(Theme.line)
            .listRowSeparator(.hidden, edges: .top)
            .listRowInsets(EdgeInsets(top: 12, leading: 18, bottom: 12, trailing: 18))
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            .navigationLinkIndicatorVisibility(.hidden)
    }

    /// Titles, headings and notes: no dividers, tighter.
    func quietRow(top: CGFloat = 4, bottom: CGFloat = 4) -> some View {
        listRowBackground(Color.clear).listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: top, leading: 18, bottom: bottom, trailing: 18))
    }

    /// Rows inside a rounded group, for Settings and forms.
    func panelRow() -> some View {
        listRowBackground(Theme.panel).listRowSeparatorTint(Theme.line)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }

    /// The rounded panel.
    func panel() -> some View {
        padding(.horizontal, 14).background(Theme.panel, in: .rect(cornerRadius: 16))
    }

    /// Text box look: a panel with a visible edge.
    func field() -> some View {
        padding(.horizontal, 14).frame(minHeight: 48)
            .background(Theme.panel, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line) }
    }
}

struct Heading: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.figure(.subheadline, .semibold)).foregroundStyle(Theme.mute).textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }

    /// As a list row, so it scrolls with the list.
    func row() -> some View { quietRow(top: 20, bottom: 0) }
}

/// A tappable line inside a rounded panel.
struct PanelLine<Content: View>: View {
    var last = false
    let action: () -> Void
    @ViewBuilder let content: Content
    var body: some View {
        Button(action: action) { content.padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }
            .buttonStyle(Pressed())
            .overlay(alignment: .bottom) { if !last { Theme.line.frame(height: 1) } }
    }
}

extension Day {
    /// "Today", "Yesterday" or "Mon, Dec 28".
    var spoken: String {
        if self == .today { return "Today" }
        if days(to: .today) == 1 { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}
