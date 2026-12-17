import GlassWorkCore
import SwiftUI

/// The main window: sections on the left, the chosen one on the right under a header with the history buttons.
public struct MainWindowView<Detail: View>: View {
    @Bindable private var navigation: MainNavigation
    private let blursBehindWindow: Bool
    private let detail: (MainRoute) -> Detail
    @State private var query = ""

    /// `blursBehindWindow` is for the real window, which is transparent; tests and previews draw the fill alone.
    public init(
        navigation: MainNavigation,
        blursBehindWindow: Bool = false,
        @ViewBuilder detail: @escaping (MainRoute) -> Detail
    ) {
        self.navigation = navigation
        self.blursBehindWindow = blursBehindWindow
        self.detail = detail
    }

    private var sections: [MainSection] {
        MainSection.availableCases.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
    }

    public var body: some View {
        HStack(spacing: 0) {
            MainSidebar(
                sections: sections,
                selection: navigation.route.section,
                query: $query
            ) { navigation.go(to: MainRoute(section: $0)) }
                .padding(MainChrome.sidebarInset)
            VStack(spacing: 0) {
                MainHeader(
                    title: navigation.route.title,
                    canGoBack: navigation.canGoBack,
                    canGoForward: navigation.canGoForward,
                    back: navigation.goBack,
                    forward: navigation.goForward
                )
                detail(navigation.route)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                if blursBehindWindow { MainWindowGlass() }
                MainChrome.windowFill
            }
            .ignoresSafeArea()
        }
        .overlayPreferenceValue(MainHeaderAccessoryKey.self) { accessory in
            if let accessory {
                accessory
                    .padding(.top, 12)
                    .padding(.trailing, 33)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
        .ignoresSafeArea()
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
                    Text(heading).font(.system(size: 15, weight: .semibold))
                    Text(message)
                        .font(.system(size: 13))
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
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(section.tint.gradient, in: .rect(cornerRadius: 11))
                Text(title).font(.system(size: 15, weight: .semibold))
                if let detail {
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 44)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
        }
    }
}
