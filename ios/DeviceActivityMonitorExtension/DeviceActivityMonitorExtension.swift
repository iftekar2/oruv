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
    // First thing, before any file read: proves iOS woke us (UserDefaults only).
    OruvCore.log("ext woke start \(name)")

    // A new day for the detox: social apps open again.
    if name.hasPrefix(OruvCore.challengePrefix) { OruvCore.unlockDetox() }

    // A tick's interval starts when it's registered: nothing to do.
    if name.hasPrefix(OruvCore.tickPrefix) { return }

    let active = OruvCore.reconcile()
    OruvCore.log("ext files read, start \(name) -> \(active.keys.sorted())")
    OruvCore.noteWindows()
  }

  override func intervalDidEnd(for activity: DeviceActivityName) {
    super.intervalDidEnd(for: activity)
    let name = activity.rawValue
    logger.info("[Oruv] end \(name, privacy: .public)")
    // First thing, before any file read: proves iOS woke us (UserDefaults only).
    OruvCore.log("ext woke end \(name)")

    // The clock can read a hair before the boundary, so judge a moment later.
    var later = Date().addingTimeInterval(2)

    if let target = OruvCore.tickTarget(name) {
      // A tick stopped or replaced early (the app re-plans on every open)
      // also ends: only a tick reaching its time is a window boundary.
      guard Date() >= target.addingTimeInterval(-60) else {
        OruvCore.log("ext early end ignored \(name)")
        return
      }
      later = max(later, target.addingTimeInterval(1))
    }

    if name.hasPrefix(OruvCore.challengePrefix) { OruvCore.unlockDetox() }

    if activity == OruvCore.resumeActivity {
      var rt = OruvCore.loadRuntime()
      if let b = rt.breakUntil, b <= later { rt.breakUntil = nil }
      if let p = rt.passUntil, p <= later { rt.passUntil = nil }
      OruvCore.saveRuntime(rt)
    }

    let active = OruvCore.reconcile(at: later)
    OruvCore.log("ext files read, end \(name) -> \(active.keys.sorted())")
    OruvCore.noteWindows(at: later)
    if name.hasPrefix(OruvCore.tickPrefix) {
      OruvCore.planTicks(at: later)
      OruvCore.log("tick \(name) -> \(active.keys.sorted())")
    }
  }

  /// Doomscroll alerts: every 5 minutes of social and games (see
  /// OruvCore.nudgeReached).
  /// Doomscroll Detox: a heads-up at 25 minutes of social apps, and at 30
  /// they lock until midnight and the day counts as missed.
  override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
    super.eventDidReachThreshold(event, activity: activity)
    OruvCore.log("ext event \(event.rawValue) on \(activity.rawValue)")
    if activity == OruvCore.nudgeActivity {
      if let m = OruvCore.nudgeMinutes(event) { OruvCore.nudgeReached(minutes: m) }
      return
    }
    guard activity.rawValue == OruvCore.challengePrefix + OruvCore.detoxId,
          let c = OruvCore.loadChallenges().first(where: { $0.id == OruvCore.detoxId }) else { return }
    let now = Date()
    let key = OruvCore.dayKey(now)
    logger.info("[Oruv] detox \(event.rawValue, privacy: .public)")
    if event == OruvCore.detoxWarn, !OruvCore.detoxLockedToday(now), OruvCore.takeDetoxWarning(now) {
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
