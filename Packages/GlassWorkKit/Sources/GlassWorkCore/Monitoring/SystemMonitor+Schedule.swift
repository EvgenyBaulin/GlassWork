import Foundation
import Observation

extension SystemMonitor {
    /// How long the loop sleeps: until the earliest read falls due, a second at least and 30 s at most.
    func waitUntilNextRead() async -> TimeInterval {
        let now = Date()
        var plan = await sampler.plan(for: demand, at: now)
        if demand.battery {
            plan.dates.append(ReadSchedule.eventDrivenDate(
                last: lastBattery, interval: eventDrivenInterval, event: batteryEvent, now: now
            ))
        }
        if demand.disk {
            plan.dates.append(ReadSchedule.eventDrivenDate(
                last: lastVolumes, interval: eventDrivenInterval, event: volumesEvent, now: now
            ))
        }
        if demand.slowProcesses {
            plan.dates.append(ReadSchedule.dueDate(last: lastSlow, pace: slowInterval, now: now))
        }
        if demand.devices {
            plan.dates.append(ReadSchedule.dueDate(last: lastDevices, pace: Self.occasionalInterval, now: now))
        }
        if demand.timeMachine {
            plan.dates.append(ReadSchedule.dueDate(last: lastTimeMachine, pace: Self.occasionalInterval, now: now))
        }
        if let deadline = everydayDeadline(at: now) { plan.dates.append(deadline) }
        plan.everyTick = plan.everyTick || storesNeedEveryTick
        return ReadSchedule.nextWake(now: now, tickInterval: effectiveInterval, plan: plan).timeIntervalSince(now)
    }

    /// Timers and Keep Awake have to end on time, the adapter has to stop, and developer modules and app lists keep
    /// their own paces. All of them look at the clock on each tick, so the loop keeps ticking for them.
    var storesNeedEveryTick: Bool {
        demand.nowPlaying || nowPlaying.isRunning
            || demand.liveApps || !demand.developer.isEmpty
    }

    /// A timer started or Keep Awake switched on during a long sleep has to be looked at every tick from now on, so
    /// the loop wakes as soon as that need appears.
    func wakeWhenStoresNeedTicks() {
        // One watch at a time, however often the loop stops and starts.
        guard !isWatchingStores else { return }
        isWatchingStores = true
        // Only the stores: demand has its own wake, and it is set often with the same value.
        let needed = withObservationTracking {
            (everydayDeadline(at: Date()), nowPlaying.isRunning)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.isWatchingStores = false
                if self.loop != nil {
                    self.sleeper.wake()
                } else if self.hasStopped {
                    self.pausedLoop?.cancel()
                    self.pausedLoop = nil
                    self.keepTimeWhilePaused()
                }
                self.wakeWhenStoresNeedTicks()
            }
        }
        _ = needed
    }

    /// A panel or the main window is open (the flag the developer modules use for it).
    var panelIsOpen: Bool {
        demand.developerLive
    }

    /// Battery and volumes follow events; a panel keeps the old pace and the rest has a slow safety net.
    var eventDrivenInterval: TimeInterval {
        ReadSchedule.eventDrivenInterval(panelOpen: panelIsOpen, panelInterval: slowInterval)
    }

    /// Starts and stops the event sources with the demand.
    func watchEvents() {
        if demand.battery, powerWatcher == nil {
            powerWatcher = PowerSourceWatcher { [weak self] in
                self?.batteryEvent = true
                self?.sleeper.wake()
            }
        } else if !demand.battery {
            powerWatcher = nil
        }
        if demand.disk, volumeWatcher == nil {
            volumeWatcher = VolumeWatcher { [weak self] in
                self?.volumesEvent = true
                self?.sleeper.wake()
            }
        } else if !demand.disk {
            volumeWatcher = nil
        }
    }
}

extension SystemMonitor {
    /// Idle and paused timers have no deadline. Keep Awake polls only while its battery rule needs data.
    func everydayDeadline(at now: Date) -> Date? {
        var dates = everyday.data.timers.filter { !$0.isPaused }.compactMap(\.endDate)
        if everyday.isKeepingAwake {
            if let end = everyday.keepAwakeEnds { dates.append(end) }
            if everyday.keepAwakeRule.batteryFloor > 0 { dates.append(now.addingTimeInterval(pausedInterval)) }
        }
        return dates.min()
    }

    /// Sleep directly until useful work is due, and keep no task when nothing needs the clock.
    func keepTimeWhilePaused() {
        guard pausedLoop == nil, let deadline = everydayDeadline(at: Date()) else { return }
        pausedLoop = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(deadline.timeIntervalSinceNow, 0))) } catch { return }
            guard let self, !Task.isCancelled, hasStopped else { return }
            let needsBattery = everyday.isKeepingAwake && everyday.keepAwakeRule.batteryFloor > 0
            let battery = needsBattery ? await Task.detached { BatteryReader.sample() }.value : nil
            guard !Task.isCancelled, hasStopped else { return }
            everyday.tick(at: Date(), battery: battery)
            pausedLoop = nil
            keepTimeWhilePaused()
        }
    }
}
