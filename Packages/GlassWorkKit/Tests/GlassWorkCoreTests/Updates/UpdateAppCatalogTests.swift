import Foundation
@testable import GlassWorkCore
import Testing

struct UpdateAppCatalogTests {
    @Test func receiptsCaskLinksAndNestedBundles() throws {
        // Keep generated files inside this checkout, including during isolated package validation.
        var root = URL(filePath: #filePath)
        for _ in 0 ..< 4 { root.deleteLastPathComponent() }
        let scratch = root.appending(path: ".build/update-catalog-\(UUID().uuidString)")
        let manager = FileManager.default
        defer { try? manager.removeItem(at: scratch) }
        let applications = scratch.appending(path: "Applications")
        let userApps = scratch.appending(path: "UserApps")
        let casks = scratch.appending(path: "Caskroom")
        let plist = try UpdateFixture.data("app-info.plist")
        let store = applications.appending(path: "Store.app/Contents")
        let brewed = applications.appending(path: "Brewed.app/Contents")
        let standalone = userApps.appending(path: "Standalone.app/Contents")
        for folder in [store, brewed, standalone] {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            try plist.write(to: folder.appending(path: "Info.plist"))
        }
        try manager.createDirectory(at: store.appending(path: "_MASReceipt"), withIntermediateDirectories: true)
        let nested = standalone.appending(path: "Helpers/Helper.app/Contents")
        try manager.createDirectory(at: nested, withIntermediateDirectories: true)
        try plist.write(to: nested.appending(path: "Info.plist"))
        let caskVersion = casks.appending(path: "editor/1.2.3")
        try manager.createDirectory(at: caskVersion, withIntermediateDirectories: true)
        try manager.createSymbolicLink(
            at: caskVersion.appending(path: "Brewed.app"), withDestinationURL: brewed.deletingLastPathComponent()
        )
        let catalog = UpdateAppCatalog(directories: [applications, userApps], caskDirectories: [casks])
        let apps = catalog.apps()
        #expect(apps.count == 3)
        #expect(apps.first { $0.url.lastPathComponent == "Store.app" }?.isAppStore == true)
        #expect(apps.first { $0.url.lastPathComponent == "Brewed.app" }?.isHomebrew == true)
        #expect(apps.first { $0.url.lastPathComponent == "Standalone.app" }?.isHomebrew == false)
        #expect(!apps.contains { $0.url.lastPathComponent == "Helper.app" })
    }
}
