import AppIntents
import CoreGraphics
import Foundation
import ImageIO

public struct WidgetCalendarEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Calendar")
    public static let defaultQuery = WidgetCalendarQuery()
    public var id: String
    public var name: String
    public var detail: String
    public var isUnavailable = false
    public var color: String

    public init(_ choice: CalendarChoice) {
        id = choice.id
        name = choice.title
        detail = choice.account
        color = choice.color
    }

    private var calendarImage: DisplayRepresentation.Image? {
        CalendarColorImage.data(hex: color).map { DisplayRepresentation.Image(data: $0, isTemplate: false) }
    }

    init(unavailableID: String) {
        id = unavailableID
        isUnavailable = true
        name = ""
        detail = ""
        color = ""
    }

    public var displayRepresentation: DisplayRepresentation {
        if isUnavailable {
            DisplayRepresentation(title: "Use app settings", subtitle: "Source is no longer available")
        } else {
            DisplayRepresentation(title: "\(name)", subtitle: "\(detail)", image: calendarImage)
        }
    }
}

/// A tiny color swatch travels with each calendar option.
private enum CalendarColorImage {
    static func data(hex: String) -> Data? {
        guard let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16),
              let context = CGContext(
                  data: nil, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 96,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        context.setFillColor(CGColor(
            red: CGFloat((value >> 16) & 255) / 255,
            green: CGFloat((value >> 8) & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: 1
        ))
        context.fillEllipse(in: CGRect(x: 2, y: 2, width: 20, height: 20))
        guard let image = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

/// Reads only the shared snapshot. Missing IDs stay in the intent so a partial deletion falls back as a whole.
public struct WidgetCalendarQuery: EntityQuery {
    private var store: SnapshotStore

    public init() { store = SnapshotStore() }

    public init(store: SnapshotStore) { self.store = store }

    public func suggestedEntities() async throws -> [WidgetCalendarEntity] {
        guard let snapshot = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key) else { return [] }
        return (snapshot.instanceData?.calendars ?? []).map(WidgetCalendarEntity.init)
    }

    public func entities(for identifiers: [String]) async throws -> [WidgetCalendarEntity] {
        let options = try await suggestedEntities()
        return identifiers.map { id in options.first { $0.id == id } ?? WidgetCalendarEntity(unavailableID: id) }
    }
}

public struct WidgetRateEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Rate pair")
    public static let defaultQuery = WidgetRateQuery()
    public var id: String
    public var name: String
    public var detail: String
    public var isUnavailable = false

    public init(_ choice: RatePair) {
        id = choice.id
        name = choice.id
        detail = ""
    }

    init(unavailableID: String) {
        id = unavailableID
        isUnavailable = true
        name = ""
        detail = ""
    }

    public var displayRepresentation: DisplayRepresentation {
        if isUnavailable {
            DisplayRepresentation(title: "Use app settings", subtitle: "Source is no longer available")
        } else {
            DisplayRepresentation(title: "\(name)", subtitle: "\(detail)")
        }
    }
}

/// Reads only the shared snapshot. Missing IDs stay in the intent so a partial deletion falls back as a whole.
public struct WidgetRateQuery: EntityQuery {
    private var store: SnapshotStore

    public init() { store = SnapshotStore() }

    public init(store: SnapshotStore) { self.store = store }

    public func suggestedEntities() async throws -> [WidgetRateEntity] {
        guard let snapshot = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key) else { return [] }
        return (snapshot.rates?.settings?.pairs ?? []).map(WidgetRateEntity.init)
    }

    public func entities(for identifiers: [String]) async throws -> [WidgetRateEntity] {
        let options = try await suggestedEntities()
        return identifiers.map { id in options.first { $0.id == id } ?? WidgetRateEntity(unavailableID: id) }
    }
}

public struct WidgetWeatherEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Weather city")
    public static let defaultQuery = WidgetWeatherQuery()
    public var id: Int
    public var name: String
    public var detail: String
    public var isUnavailable = false

    public init(_ choice: WeatherPlace) {
        id = choice.id
        name = choice.name
        detail = choice.country
    }

    init(unavailableID: Int) {
        id = unavailableID
        isUnavailable = true
        name = ""
        detail = ""
    }

    public var displayRepresentation: DisplayRepresentation {
        if isUnavailable {
            DisplayRepresentation(title: "Use app settings", subtitle: "Source is no longer available")
        } else if id == WeatherPlace.currentLocationID {
            DisplayRepresentation(title: "Current location", subtitle: "\(name)")
        } else {
            DisplayRepresentation(title: "\(name)", subtitle: "\(detail)")
        }
    }
}

/// Reads only the shared snapshot. Missing IDs stay in the intent so a partial deletion falls back as a whole.
public struct WidgetWeatherQuery: EntityQuery {
    private var store: SnapshotStore

    public init() { store = SnapshotStore() }

    public init(store: SnapshotStore) { self.store = store }

    public func suggestedEntities() async throws -> [WidgetWeatherEntity] {
        guard let snapshot = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key) else { return [] }
        return (snapshot.instanceData?.weatherPlaces ?? []).map(WidgetWeatherEntity.init)
    }

    public func entities(for identifiers: [Int]) async throws -> [WidgetWeatherEntity] {
        let options = try await suggestedEntities()
        return identifiers.map { id in options.first { $0.id == id } ?? WidgetWeatherEntity(unavailableID: id) }
    }
}

public struct WidgetClockEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Clock city")
    public static let defaultQuery = WidgetClockQuery()
    public var id: String
    public var name: String
    public var detail: String
    public var isUnavailable = false

    public init(_ choice: WorldCity) {
        id = choice.id
        name = choice.name
        detail = choice.timeZone
    }

    init(unavailableID: String) {
        id = unavailableID
        isUnavailable = true
        name = ""
        detail = ""
    }

    public var displayRepresentation: DisplayRepresentation {
        if isUnavailable {
            DisplayRepresentation(title: "Use app settings", subtitle: "Source is no longer available")
        } else {
            DisplayRepresentation(title: "\(name)", subtitle: "\(detail)")
        }
    }
}

/// Reads only the shared snapshot. Missing IDs stay in the intent so a partial deletion falls back as a whole.
public struct WidgetClockQuery: EntityQuery {
    private var store: SnapshotStore

    public init() { store = SnapshotStore() }

    public init(store: SnapshotStore) { self.store = store }

    public func suggestedEntities() async throws -> [WidgetClockEntity] {
        guard let snapshot = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key) else { return [] }
        return snapshot.everyday.cities.filter { TimeZone(identifier: $0.timeZone) != nil }.map(WidgetClockEntity.init)
    }

    public func entities(for identifiers: [String]) async throws -> [WidgetClockEntity] {
        let options = try await suggestedEntities()
        return identifiers.map { id in options.first { $0.id == id } ?? WidgetClockEntity(unavailableID: id) }
    }
}

public struct WidgetTodoListEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Reminder list")
    public static let defaultQuery = WidgetTodoListQuery()
    public var id: String
    public var name: String
    public var detail: String
    public var isUnavailable = false
    public var color: String

    public init(_ choice: CalendarChoice) {
        id = choice.id
        name = choice.title
        detail = choice.account
        color = choice.color
    }

    private var calendarImage: DisplayRepresentation.Image? {
        CalendarColorImage.data(hex: color).map { DisplayRepresentation.Image(data: $0, isTemplate: false) }
    }

    init(unavailableID: String) {
        id = unavailableID
        isUnavailable = true
        name = ""
        detail = ""
        color = ""
    }

    public var displayRepresentation: DisplayRepresentation {
        if isUnavailable {
            DisplayRepresentation(title: "Use app settings", subtitle: "Source is no longer available")
        } else {
            DisplayRepresentation(title: "\(name)", subtitle: "\(detail)", image: calendarImage)
        }
    }
}

/// Reads only the shared snapshot. Missing IDs stay in the intent so a partial deletion falls back as a whole.
public struct WidgetTodoListQuery: EntityQuery {
    private var store: SnapshotStore

    public init() { store = SnapshotStore() }

    public init(store: SnapshotStore) { self.store = store }

    public func suggestedEntities() async throws -> [WidgetTodoListEntity] {
        guard let snapshot = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key) else { return [] }
        return (snapshot.instanceData?.reminderLists ?? []).map(WidgetTodoListEntity.init)
    }

    public func entities(for identifiers: [String]) async throws -> [WidgetTodoListEntity] {
        let options = try await suggestedEntities()
        return identifiers.map { id in options.first { $0.id == id } ?? WidgetTodoListEntity(unavailableID: id) }
    }
}
