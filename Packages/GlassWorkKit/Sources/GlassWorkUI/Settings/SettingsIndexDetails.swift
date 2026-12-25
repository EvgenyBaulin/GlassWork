import GlassWorkCore

/// The rows of the detailed module pages that are not in the option table.
extension SettingsIndex {
    static var detailPages: [SettingsResult] {
        weatherDetails + todoDetails + clockDetails + playerDetails + clipboardDetails + keepAwakeDetails
    }

    /// Each row is its id, then the English and the Russian title.
    private static func details(
        _ destination: SettingsDestination, _ path: [String], _ rows: [[String]]
    ) -> [SettingsResult] {
        rows.map { row in
            SettingsResult(
                setting: SearchableSetting(id: "detail.\(row[0])", english: row[1], russian: row[2], keywords: []),
                destination: destination,
                path: path
            )
        }
    }

    private static var weatherDetails: [SettingsResult] {
        details(.module(.weather), ["Menu Bar", "Weather"], [
            ["weather.feelsLike", "Feels like", "Ощущается как"],
            ["weather.humidity", "Humidity", "Влажность"],
            ["weather.wind", "Wind", "Ветер"],
            ["weather.uv", "UV index", "УФ-индекс"],
            ["weather.precipitation", "Precipitation", "Осадки"],
            ["weather.hourly", "Hours in the forecast", "Часов в прогнозе"],
            ["weather.daily", "Days in the forecast", "Дней в прогнозе"],
            ["weather.city", "Search for a city", "Найти город"],
            ["weather.temperature", "Temperature", "Температура"],
            ["weather.windUnit", "Wind speed", "Скорость ветра"],
            ["weather.precipitationUnit", "Precipitation unit", "Единица осадков"],
            ["weather.refresh", "Refresh every", "Обновлять каждые"],
        ])
    }

    private static var todoDetails: [SettingsResult] {
        details(.module(.todos), ["Menu Bar", "To-Dos"], [
            ["todos.horizon", "Due within", "Срок выполнения"],
            ["todos.priority", "Minimum priority", "Минимальный приоритет"],
            ["todos.newItems", "New reminders go to", "Новые напоминания добавлять в список"],
            ["todos.rows", "Maximum rows", "Число строк"],
            ["todos.due", "Show due date", "Показывать срок"],
            ["todos.list", "Show reminder list", "Показывать название списка"],
            ["todos.showPriority", "Show priority", "Показывать приоритет"],
        ])
    }

    private static var clockDetails: [SettingsResult] {
        details(.module(.worldClocks), ["Menu Bar", "World Clocks"], [
            ["clocks.labels", "Show city labels", "Показывать подписи городов"],
            ["clocks.date", "Show date", "Показывать дату"],
            ["clocks.offset", "Show time difference", "Показывать разницу во времени"],
            ["clocks.workingHours", "Show working hours", "Показывать рабочие часы"],
            ["clocks.primary", "Main clock city", "Город основных часов"],
            ["clocks.search", "Add a city", "Добавить город"],
            ["clocks.format", "Clock format", "Формат часов"],
            ["clocks.seconds", "Seconds", "Секунды"],
            ["clocks.workStart", "Working day starts", "Начало рабочего дня"],
            ["clocks.workEnd", "Working day ends", "Конец рабочего дня"],
        ])
    }

    private static var playerDetails: [SettingsResult] {
        details(.module(.nowPlaying), ["Menu Bar", "Now Playing"], [
            ["nowPlaying.cover", "Cover", "Обложка"],
            ["nowPlaying.source", "Player name", "Название плеера"],
            ["nowPlaying.album", "Album", "Альбом"],
            ["nowPlaying.progress", "Progress", "Прогресс"],
            ["nowPlaying.time", "Time on the right", "Время справа"],
            ["nowPlaying.player", "Show music from", "Показывать музыку из"],
            ["nowPlaying.textSize", "Text size", "Размер текста"],
            ["nowPlaying.paused", "Hide while paused", "Скрывать на паузе"],
        ])
    }

    private static var clipboardDetails: [SettingsResult] {
        details(.module(.clipboard), ["Menu Bar", "Clipboard"], [
            ["clipboard.retention", "Keep for", "Срок хранения"],
            ["clipboard.size", "History size", "Размер истории"],
            ["clipboard.image", "Largest image", "Наибольшая картинка"],
            ["clipboard.lastItem", "Show the last item in the menu bar", "Показывать последнюю запись в строке меню"],
            ["clipboard.plain", "Paste as plain text by default", "Вставлять как простой текст по умолчанию"],
        ])
    }

    private static var keepAwakeDetails: [SettingsResult] {
        details(.keepAwake, ["Keep Awake"], [
            ["keepAwake.presets", "Quick lengths", "Быстрые длительности"],
            ["keepAwake.ownLength", "Own length", "Своя длительность"],
            ["keepAwake.schedule", "Schedule", "Расписание"],
            ["keepAwake.agents", "AI tools that count", "Какие ИИ-инструменты учитывать"],
            ["keepAwake.builds", "Build tools that count", "Какие сборки учитывать"],
            ["keepAwake.folders", "Download folders", "Папки загрузок"],
        ])
    }
}
