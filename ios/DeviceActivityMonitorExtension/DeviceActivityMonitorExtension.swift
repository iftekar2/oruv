import DeviceActivity
import Foundation
import ManagedSettings
import os.log

private let logger = Logger(subsystem: "app.iftekarhossain.oruv", category: "DeviceActivityMonitor")

/// Wakes up at schedule, session, break and one-minute-pass boundaries and
/// makes the shield stores match OruvCore's rules. Rules live in
/// OruvShieldCore.swift (copied from ios/Shared).
class DeviceActivityMonitorExtension: DeviceActivityMonitor {
  override func intervalDidStart(for activity: DeviceActivityName) {
    super.intervalDidStart(for: activity)
    let name = activity.rawValue
    logger.info("[Oruv] start \(name, privacy: .public)")

    // A new day for the detox: social apps open again.
    if name.hasPrefix(OruvCore.challengePrefix) { OruvCore.unlockDetox() }

    if name.hasPrefix(OruvCore.schedulePrefix) {
      let id = String(name.dropFirst(OruvCore.schedulePrefix.count))
      if let sh = OruvCore.loadShields().first(where: { $0.id == id }), sh.scheduleCovers(Date()) {
        OruvCore.appendEvent(.init(id: OruvCore.newId(), type: "sched_start", at: Date(), shieldId: id))
      }
    }
    OruvCore.reconcile()
  }

  override func intervalDidEnd(for activity: DeviceActivityName) {
    super.intervalDidEnd(for: activity)
    let name = activity.rawValue
    logger.info("[Oruv] end \(name, privacy: .public)")

    // The clock can read a hair before the boundary, so judge a moment later.
    let later = Date().addingTimeInterval(2)

    if name.hasPrefix(OruvCore.schedulePrefix) {
      let id = String(name.dropFirst(OruvCore.schedulePrefix.count))
      let started = OruvCore.loadEvents().last(where: { $0.shieldId == id && ($0.type == "sched_start" || $0.type == "sched_end") })
      if started?.type == "sched_start" {
        OruvCore.appendEvent(.init(id: OruvCore.newId(), type: "sched_end", at: Date(), shieldId: id))
      }
    }

    if name.hasPrefix(OruvCore.challengePrefix) { OruvCore.unlockDetox() }

    if activity == OruvCore.resumeActivity {
      var rt = OruvCore.loadRuntime()
      if let b = rt.breakUntil, b <= later { rt.breakUntil = nil }
      if let p = rt.passUntil, p <= later { rt.passUntil = nil }
      OruvCore.saveRuntime(rt)
    }

    OruvCore.reconcile(at: later)
  }

  /// Doomscroll Detox: a heads-up at 25 minutes of social apps, and at 30
  /// they lock until midnight and the day counts as missed.
  override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
    super.eventDidReachThreshold(event, activity: activity)
    guard activity.rawValue == OruvCore.challengePrefix + OruvCore.detoxId,
          let c = OruvCore.loadChallenges().first(where: { $0.id == OruvCore.detoxId }) else { return }
    let now = Date()
    let key = OruvCore.dayKey(now)
    logger.info("[Oruv] detox \(event.rawValue, privacy: .public)")
    if event == OruvCore.detoxWarn {
      OruvCore.notify(id: "oruv.chx.warn.\(key)", title: c.title,
                      body: "5 minutes of social left today. Make them count.")
    } else if event == OruvCore.detoxLimit, !OruvCore.detoxLockedToday(now) {
      OruvCore.lockDetox(at: now)
      OruvCore.appendEvent(.init(
        id: OruvCore.newId(), type: "challenge_limit", at: now, challengeId: OruvCore.detoxId))
      OruvCore.notify(id: "oruv.chx.limit.\(key)", title: c.title,
                      body: "That’s 30 minutes. Social apps rest until midnight.")
    }
  }
}
