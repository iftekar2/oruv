import DeviceActivity
import Foundation
import ManagedSettings
import os.log
import UserNotifications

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

    // Remember that iOS has this usage counter running today.
    OruvCore.markCounting(activity)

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
      OruvCore.cancelBackups(at: later)
      OruvCore.planTicks(at: later)
      // Starts any counter iOS hasn't started for the new day.
      OruvCore.syncChallengeMonitors()
      OruvCore.ensureNudgeMonitor()
      OruvCore.log("tick \(name) -> \(active.keys.sorted())")
    }
  }

  /// Doomscroll alerts: every 5 minutes of social and games (see
  /// OruvCore.nudgeReached).
  /// Doomscroll Detox: a heads-up at 25 minutes of social apps, and at 30
  /// they lock until midnight and the day counts as missed.
  /// Phone-free Mornings: a heads-up at 3 minutes between 7 and 9 AM, and at
  /// 5 the morning counts as missed (nothing locks).
  override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
    super.eventDidReachThreshold(event, activity: activity)
    OruvCore.log("ext event \(event.rawValue) on \(activity.rawValue)")
    if activity == OruvCore.nudgeActivity {
      if let m = OruvCore.nudgeMinutes(event) { OruvCore.nudgeReached(minutes: m) }
      return
    }
    guard activity.rawValue.hasPrefix(OruvCore.challengePrefix) else { return }
    let id = String(activity.rawValue.dropFirst(OruvCore.challengePrefix.count))
    guard let c = OruvCore.loadChallenges().first(where: { $0.id == id }) else { return }
    let now = Date()
    let key = OruvCore.dayKey(now)
    guard let used = OruvCore.usageReached(event, challenge: id, at: now) else { return }
    logger.info("[Oruv] \(id, privacy: .public) \(used) min")

    switch id {
    case OruvCore.detoxId:
      if OruvCore.detoxLockedToday(now) { return }
      if used >= OruvCore.detoxLimit {
        OruvCore.lockDetox(at: now)
        OruvCore.appendEvent(.init(
          id: OruvCore.newId(), type: "challenge_limit", at: now, challengeId: id))
        OruvCore.notify(id: "oruv.chx.limit.\(key)", title: c.title,
                        body: "That’s 30 minutes. Social apps rest until midnight.")
      } else if used >= OruvCore.detoxWarn, OruvCore.takeOnce(id, "warn", now) {
        let left = OruvCore.detoxLimit - used
        OruvCore.notify(id: "oruv.chx.warn.\(key)", title: c.title,
                        body: "\(left) minute\(left == 1 ? "" : "s") of social left today. Make \(left == 1 ? "it" : "them") count.")
      }
    case OruvCore.morningsId:
      if used >= OruvCore.morningsLimit {
        guard OruvCore.takeOnce(id, "limit", now) else { return }
        OruvCore.appendEvent(.init(
          id: OruvCore.newId(), type: "challenge_limit", at: now, challengeId: id))
        UNUserNotificationCenter.current().removePendingNotificationRequests(
          withIdentifiers: ["oruv.ch.done.\(id).\(key)"])
        OruvCore.notify(id: "oruv.chx.limit.\(id).\(key)", title: c.title,
                        body: "That’s 5 minutes, so this morning is missed. Tomorrow’s a fresh start.")
      } else if used >= OruvCore.morningsWarn, OruvCore.takeOnce(id, "warn", now) {
        OruvCore.notify(id: "oruv.chx.warn.\(id).\(key)", title: c.title,
                        body: "That’s \(used) minutes. Put the phone down to keep your morning.")
      }
    default:
      break
    }
  }
}
