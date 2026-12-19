import GlassWorkCore
import SwiftUI

/// The main window: a system sidebar on the left and the chosen section on the right, with back and forward buttons
/// and the page title in the window's toolbar.
public struct MainWindowView<Detail: View>: View {
    @Bindable private var navigation: MainNavigation
    private let detail: (MainRoute) -> Detail
    @State private var query = ""

    public init(navigation: MainNavigation, @ViewBuilder detail: @escaping (MainRoute) -> Detail) {
        self.navigation = navigation
        self.detail = detail
    }

    private var sections: [MainSection] {
        MainSection.availableCases.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
    }

    public var body: some View {
        NavigationSplitView {
            MainSidebar(
                sections: sections,
                selection: Binding(
                    get: { navigation.route.section },
                    set: { navigation.go(to: MainRoute(section: $0)) }
                )
            )
            .navigationSplitViewColumnWidth(
                min: MainChrome.sidebarMinWidth,
                ideal: MainChrome.sidebarIdealWidth,
                max: MainChrome.sidebarMaxWidth
            )
        } detail: {
            detail(navigation.route)
                .keyboardListNavigation(capturesWindowKeys: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .toolbar {
                    ToolbarItemGroup(placement: .navigation) {
                        Button(action: navigation.goBack) {
                            Label(loc("Back"), systemImage: "chevron.left")
                        }
                        .disabled(!navigation.canGoBack)
                        .help(loc("Back"))
                        Button(action: navigation.goForward) {
                            Label(loc("Forward"), systemImage: "chevron.right")
                        }
                        .disabled(!navigation.canGoForward)
                        .help(loc("Forward"))
                    }
                }
        }
        .searchable(text: $query, placement: .sidebar, prompt: loc("Search"))
    }
}

/// Heading, one line under it and the content, as every section of the main window starts.
public struct MainSectionPage<Content: View>: View {
    private let heading: String
    private let message: String
    private let content: Content

    public init(heading: String, message: String, @ViewBuilder content: () -> Content) {
        self.heading = heading
        self.message = message
        self.content = content()
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(heading).font(.headline)
                    Text(message)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 2)
                content
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A section that is not built yet.
public struct SectionPlaceholder: View {
    private let section: MainSection
    private let heading: String
    private let note: String
    private let title: String
    private let detail: String?

    public init(
        _ section: MainSection,
        heading: String? = nil,
        note: String? = nil,
        title: String? = nil,
        detail: String? = nil
    ) {
        self.section = section
        self.heading = heading ?? section.title
        self.note = note ?? loc("This section is not ready yet.")
        self.title = title ?? loc("Coming soon")
        self.detail = detail
    }

    public var body: some View {
        MainSectionPage(heading: heading, message: note) {
            VStack(spacing: 10) {
                Image(systemName: section.symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(section.tint.gradient, in: .rect(cornerRadius: 11))
                Text(title).font(.headline)
                if let detail {
                    Text(detail)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 44)
            .background(PageStyle.cardFill, in: .rect(cornerRadius: PageStyle.cornerRadius))
        }
    }
}
