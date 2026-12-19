import Foundation

extension SystemMonitor {
    func tick() async {
        await refreshGate.run { [self] in
            guard !hasStopped, !Task.isCancelled else { return }
            await collect()
        }
    }

    private func collect() async {
        let version = generation
        if forceSlow {
            lastSlow = .distantPast
            lastBattery = nil
            lastVolumes = nil
            forceSlow = false
        }
        let now = Date()
        watchEvents()
        let includeSlow = now.timeIntervalSince(lastSlow) >= slowInterval
        if includeSlow {
            lastSlow = now
        }
        var events: EventReads = []
        if demand.battery, ReadSchedule.isDue(
            last: lastBattery, interval: eventDrivenInterval, event: batteryEvent, at: now
        ) {
            events.insert(.battery)
            lastBattery = now
            batteryEvent = false
        }
        if demand.disk, ReadSchedule.isDue(
            last: lastVolumes, interval: eventDrivenInterval, event: volumesEvent, at: now
        ) {
            events.insert(.volumes)
            lastVolumes = now
            volumesEvent = false
        }
        let reading = await sampler.read(
            demand, includeSlow: includeSlow, events: events, temperature: temperatureSource
        )
        guard version == generation, !Task.isCancelled else { return }
        apply(reading, at: reading.date)
        everyday.tick(at: now, battery: battery)
        var networkDemand = demand.developer
        if demand.network { networkDemand.insert(.network) }
        developer.tick(at: now, demand: networkDemand, live: demand.developerLive)
        apps.tick(at: now, isLive: demand.liveApps)
        weather.tick(at: now)
        rates.tick(at: now)
        clipboard.tick(at: now)
        nowPlaying.tick(wanted: demand.nowPlaying, at: now)
        simulators.tick(wanted: demand.simulators, at: now)
        readOccasional(at: now)
        onUpdate?()
    }
}
