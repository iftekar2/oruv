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

    if activity == OruvCore.resumeActivity {
      var rt = OruvCore.loadRuntime()
      if let b = rt.breakUntil, b <= later { rt.breakUntil = nil }
      if let p = rt.passUntil, p <= later { rt.passUntil = nil }
      OruvCore.saveRuntime(rt)
    }

    OruvCore.reconcile(at: later)
  }
}
