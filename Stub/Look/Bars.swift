import SwiftUI

/// The flat bar from the design: four tabs, blue for the current one.
struct TabBar: View {
    @Binding var screen: Screen
    private let tabs: [(Screen, String, String)] = [
        (.capture, "Capture", "camera"), (.log, "Log", "list.bullet.rectangle.portrait"),
        (.claims, "Write-offs", "checklist"), (.taxTime, "Tax time", "folder"),
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.0) { tab, title, symbol in
                Button { screen = tab } label: {
                    VStack(spacing: 4) {
                        Image(systemName: symbol).font(.system(size: 20)).frame(height: 24)
                        Text(title).font(.custom("PublicSans-Medium", fixedSize: 11))
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(screen == tab ? Theme.blue : Theme.mute)
                    .contentShape(.rect)
                }
                .buttonStyle(Pressed())
                .accessibilityAddTraits(screen == tab ? .isSelected : [])
            }
        }
        .padding(.top, 6)
        .background(Theme.ground)
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }
}

/// A tab's title with its buttons on the same line, and the gear always last.
struct PageHeader<Extra: View>: View {
    let title: String
    @ViewBuilder var extra: Extra
    @State private var showingSettings = false

    var body: some View {
        HStack(spacing: 4) {
            Text(title).font(.figure(.largeTitle, .bold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            extra
            IconButton(symbol: "gearshape", label: "Settings") { showingSettings = true }
        }
        .padding(.trailing, -10)
        .sheet(isPresented: $showingSettings) { SettingsSheet() }
    }
}

extension PageHeader where Extra == EmptyView {
    init(title: String) { self.init(title: title) { EmptyView() } }
}

extension View {
    /// A tab's own list: its title scrolls with it, and rows don't show through the clock.
    func rootPage(_ title: String) -> some View {
        slateList()
            .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 1).background(Theme.ground) }
            .navigationTitle(title)
            .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

struct IconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 19)).foregroundStyle(Theme.mute).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(Pressed()).accessibilityLabel(label)
    }
}
