import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI

/// The full sample of a widget with every text the user or a service can write made far longer than its place.
@MainActor
enum WidgetLongTextSamples {
    static let text = "Квартальное планирование распределённой команды и разбор замечаний по обновлению платформы"
    static let word = "Достопримечательностиархитектурногонаследия"

    static func snapshot(for kind: WidgetKind) -> WidgetSnapshot {
        var snapshot = WidgetFitSamples.snapshot(for: kind)
        agenda(&snapshot)
        everyday(&snapshot)
        machine(&snapshot)
        developer(&snapshot)
        github(&snapshot)
        media(&snapshot)
        screenTime(&snapshot)
        return snapshot
    }

    private static func agenda(_ snapshot: inout WidgetSnapshot) {
        for index in snapshot.events.indices {
            snapshot.events[index].title = text
            snapshot.events[index].location = text
        }
        for index in snapshot.todos.indices {
            snapshot.todos[index].title = text
            snapshot.todos[index].listName = word
        }
        for index in snapshot.words.indices {
            snapshot.words[index].word = word
            snapshot.words[index].definition = "\(text). \(text)."
            snapshot.words[index].example = text
            snapshot.words[index].synonyms = [word, word]
        }
    }

    private static func everyday(_ snapshot: inout WidgetSnapshot) {
        if !snapshot.everyday.note.isEmpty {
            snapshot.everyday.note = "\(text)\n\(word)\n\(text)"
        }
        for index in snapshot.everyday.dates.indices {
            snapshot.everyday.dates[index].title = text
        }
        for index in snapshot.everyday.cities.indices {
            snapshot.everyday.cities[index].name = word
        }
        for index in snapshot.everyday.timers.indices {
            snapshot.everyday.timers[index].title = text
        }
        snapshot.place?.name = word
    }

    private static func machine(_ snapshot: inout WidgetSnapshot) {
        for index in snapshot.processes.indices {
            snapshot.processes[index].name = word
        }
        snapshot.apps = snapshot.apps == nil ? nil : snapshot.processes
        snapshot.memoryApps = snapshot.memoryApps == nil ? nil : snapshot.processes
        for index in snapshot.volumes.indices {
            snapshot.volumes[index].name = word
        }
        for index in (snapshot.devices ?? []).indices {
            snapshot.devices?[index].name = text
        }
    }

    private static func developer(_ snapshot: inout WidgetSnapshot) {
        for index in snapshot.commands.indices {
            snapshot.commands[index].name = text
        }
        snapshot.endpoints = snapshot.endpoints.map { endpoint in
            var long = endpoint
            long.url = endpoint.url.appendingPathComponent("a-very-long-path-of-the-health-check-of-the-service")
            return long
        }
        // Results and history are keyed by the identifiers, which have just changed with the URL.
        snapshot.endpointChecks = rekeyed(snapshot.endpointChecks, snapshot: snapshot)
        snapshot.endpointStats = snapshot.endpointStats.map { rekeyed($0, snapshot: snapshot) }
        if let git = snapshot.git {
            snapshot.git = .repositories(git.repositories.map { repository in
                var status = repository.status
                status?.branch = "feature/\(word)-\(word)"
                return GitRepository(
                    path: "/Users/me/Developer/\(word)", status: status, lastCommit: repository.lastCommit
                )
            })
        }
        if let servers = snapshot.devServers?.servers {
            snapshot.devServers = .servers(servers.map {
                DevServer(
                    port: $0.port, pid: $0.pid, process: word, tool: word, project: word, kind: $0.kind,
                    uptime: $0.uptime
                )
            })
        }
        if case let .containers(containers, _) = snapshot.docker {
            snapshot.docker = .containers(containers.map {
                DockerContainer(
                    id: $0.id, name: word, image: "registry.example.test/\(word):latest", status: $0.status,
                    isRunning: $0.isRunning, ports: $0.ports
                )
            }, context: word)
        }
    }

    private static func rekeyed<Value>(_ values: [UUID: Value], snapshot: WidgetSnapshot) -> [UUID: Value] {
        let old = WidgetFitSamples.general.endpoints
        var result: [UUID: Value] = [:]
        for (before, after) in zip(old, snapshot.endpoints) {
            result[after.id] = values[before.id]
        }
        return result
    }

    private static func github(_ snapshot: inout WidgetSnapshot) {
        for index in snapshot.reviews.indices {
            snapshot.reviews[index].title = text
            snapshot.reviews[index].repository = "\(word)/\(word)"
        }
        for index in snapshot.runs.indices {
            snapshot.runs[index].name = text
            snapshot.runs[index].branch = word
            snapshot.runs[index].repository = "\(word)/\(word)"
        }
        for index in (snapshot.github?.requested ?? []).indices {
            snapshot.github?.requested[index].title = text
            snapshot.github?.requested[index].repository = "\(word)/\(word)"
        }
        for index in (snapshot.github?.mine ?? []).indices {
            snapshot.github?.mine[index].title = text
            snapshot.github?.mine[index].repository = "\(word)/\(word)"
        }
    }

    private static func media(_ snapshot: inout WidgetSnapshot) {
        if var data = snapshot.nowPlaying {
            data.session.track.title = text
            data.session.track.artist = word
            data.session.track.album = text
            data.session.queue = data.session.queue.map { _ in NowPlayingTrack(title: text, artist: word) }
            data.session.lyrics = data.session.lyrics.map { _ in text }
            data.outputDevice = text
            snapshot.nowPlaying = data
        }
        snapshot.personal?.photoFrame.folderName = word
        for index in (snapshot.personal?.birthdays.people ?? []).indices {
            snapshot.personal?.birthdays.people[index].name = text
        }
    }

    private static func screenTime(_ snapshot: inout WidgetSnapshot) {
        guard snapshot.screenTime.today(sampleNow) != nil else { return }
        for (index, seconds) in [30000.0, 20000, 10000].enumerated() {
            snapshot.screenTime.record(app: "\(word) \(index)", seconds: seconds, at: sampleNow)
        }
    }
}
