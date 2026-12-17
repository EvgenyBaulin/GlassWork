import GlassWorkCore
import Testing

struct MainRouteTests {
    @Test
    func releaseSectionsExcludeUnlock() {
        #expect(!MainSection.unlockEnabled)
        #expect(MainSection.availableCases == MainSection.allCases.filter { $0 != .unlock })
        #expect(MainSection(rawValue: "unlock") == .unlock)
    }

    @Test
    func hiddenRouteFallsBackAndDropsItsItem() {
        let route = MainRoute(section: .unlock, item: .init(id: "old", title: "Old link"))
        #expect(route.availableRoute == MainRoute(section: .overview))
    }

    @Test(arguments: MainSection.availableCases)
    func availableRoutesKeepTheirItems(section: MainSection) {
        let route = MainRoute(section: section, item: .init(id: "item", title: "Item"))
        #expect(route.availableRoute == route)
    }
}
