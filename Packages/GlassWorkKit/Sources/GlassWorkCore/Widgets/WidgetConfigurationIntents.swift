import AppIntents
import Foundation

/// Shared with the app so it can collect the union of calendars used by placed widgets.
public struct WidgetOptionsPackage: AppIntentsPackage {}

public protocol SnapshotConfigurationIntent: WidgetConfigurationIntent {
    var selection: WidgetInstanceSelection { get }
}

public struct CalendarWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "Widget calendars"
    public static let description =
        IntentDescription("Choose calendars for this widget. Leave empty to use app settings.")

    @Parameter(title: "Calendars")
    public var calendars: [WidgetCalendarEntity]?

    public init() {}

    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.calendarIDs = calendars?.map(\.id) ?? []
        return result
    }
}

public enum WidgetRatePeriod: String, AppEnum {
    case app, available, day, week

    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Sparkline period")
    public static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .app: "Use app settings", .available: "Available history", .day: "24 hours", .week: "7 days",
    ]

    public var period: RateHistoryPeriod? {
        switch self {
        case .app: nil
        case .available: .available
        case .day: .day
        case .week: .week
        }
    }
}

public struct RatesWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "Widget rates"
    public static let description =
        IntentDescription("Choose saved pairs and a chart period. Leave pairs empty to use app settings.")

    @Parameter(title: "Rate pairs", size: IntentCollectionSize(min: 0, max: 4))
    public var pairs: [WidgetRateEntity]?

    @Parameter(title: "Sparkline period", default: .app)
    public var period: WidgetRatePeriod

    public init() {}

    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.pairIDs = pairs?.map(\.id) ?? []
        result.period = period.period
        return result
    }
}

public struct WeatherWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "Widget weather"
    public static let description =
        IntentDescription("Choose a saved city or current location. Leave empty to use app settings.")

    @Parameter(title: "Weather city")
    public var city: WidgetWeatherEntity?

    public init() {}

    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.weatherCityID = city?.id
        return result
    }
}

public struct WorldClockWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "Widget world clock"
    public static let description =
        IntentDescription("Choose saved cities. The first city is the main clock. Leave empty to use app settings.")

    @Parameter(title: "Clock cities", size: IntentCollectionSize(min: 0, max: 6))
    public var cities: [WidgetClockEntity]?

    public init() {}

    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.clockCityIDs = cities?.map(\.id) ?? []
        return result
    }
}
