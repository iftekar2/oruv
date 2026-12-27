import Foundation
import ManagedSettings

/// Handles the buttons on Oru's shield screen.
/// Primary: "Close app" records an urge that was resisted.
/// Secondary: "Open for 1 minute" (only shown when allowed and no strict
/// shield is on) lifts non-strict shields for 60 seconds.
class ShieldActionExtension: ShieldActionDelegate {
  override func handle(
    action: ShieldAction,
    for application: ApplicationToken,
    completionHandler: @escaping (ShieldActionResponse) -> Void
  ) {
    respond(action, token: OruvCore.encodeToken(application),
            shield: OruvCore.shieldBlocking(app: application), completion: completionHandler)
  }

  override func handle(
    action: ShieldAction,
    for category: ActivityCategoryToken,
    completionHandler: @escaping (ShieldActionResponse) -> Void
  ) {
    respond(action, token: nil, shield: OruvCore.shieldBlocking(app: nil), completion: completionHandler)
  }

  override func handle(
    action: ShieldAction,
    for webDomain: WebDomainToken,
    completionHandler: @escaping (ShieldActionResponse) -> Void
  ) {
    respond(action, token: nil, shield: OruvCore.shieldBlocking(app: nil), completion: completionHandler)
  }

  private func respond(
    _ action: ShieldAction,
    token: String?,
    shield: OruvCore.ShieldSpec?,
    completion: @escaping (ShieldActionResponse) -> Void
  ) {
    let now = Date()
    let sessionId = OruvCore.loadRuntime().session.flatMap { now < $0.end ? $0.id : nil }

    // If iOS missed the midnight wake-up, a tap opens the detox's apps.
    OruvCore.syncDetoxLock(at: now)
    let detox = OruvCore.lockedByDetox(app: token.flatMap(OruvCore.decodeAppToken), at: now)
    if action == .secondaryButtonPressed && !detox && OruvCore.canOfferPass(at: now) {
      var rt = OruvCore.loadRuntime()
      let until = now.addingTimeInterval(60)
      rt.passUntil = until
      OruvCore.saveRuntime(rt)
      OruvCore.appendEvent(.init(
        id: OruvCore.newId(), type: "urge", at: now, shieldId: shield?.id,
        sessionId: sessionId, outcome: "opened_one_minute", token: token))
      OruvCore.reconcile(at: now)
      OruvCore.scheduleWake(OruvCore.resumeActivity, until: until)
      // Opening an app breaks any challenge window that's running.
      OruvCore.challengeSlip(at: now)
      completion(.defer)
      return
    }

    OruvCore.appendEvent(.init(
      id: OruvCore.newId(), type: "urge", at: now, shieldId: shield?.id,
      sessionId: sessionId, outcome: "blocked", token: token))
    completion(.close)
  }
}
