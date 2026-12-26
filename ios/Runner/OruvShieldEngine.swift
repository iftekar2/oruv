// OruvShieldEngine.swift
//
// The redesign's bridge to Screen Time: the `oruv/shields` method channel,
// the per-shield app picker and the `oruv/token_icon` platform view.
// Blocking rules live in OruvShieldCore.swift, shared with the extensions.

import Flutter
import StoreKit
import SwiftUI
import UIKit
import UserNotifications

#if canImport(FamilyControls)
import DeviceActivity
import FamilyControls
import ManagedSettings

@available(iOS 16.0, *)
final class OruvShieldEngine: NSObject {
  static let shared = OruvShieldEngine()
  private var channel: FlutterMethodChannel?
  private weak var controller: FlutterViewController?
  private let retiredKey = "oruv_v2_retired_legacy"

  func attach(to controller: FlutterViewController) {
    self.controller = controller
    let ch = FlutterMethodChannel(name: "oruv/shields", binaryMessenger: controller.binaryMessenger)
    ch.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    channel = ch
    if let registrar = controller.registrar(forPlugin: "OruvTokenIcon") {
      registrar.register(TokenIconFactory(), withId: "oruv/token_icon")
      registrar.register(TokenStackFactory(), withId: "oruv/token_stack")
      registrar.register(ScreenTimeCardFactory(), withId: "oruv/screen_time_card")
    }
    OruvHomeModel.shared.attach(messenger: controller.binaryMessenger)
  }

  func didBecomeActive() {
    if AuthorizationCenter.shared.authorizationStatus == .approved {
      // Until this build the old ScreenTimeManager started on every
      // foreground and blocked with the old app's schedules: undo that.
      OruvCore.retireLegacy()
      OruvCore.syncScheduleMonitors()
      OruvCore.ensureNudgeMonitor()
    }
    OruvCore.reconcile()
    OruvCore.noteWindows()
    channel?.invokeMethod("onResume", arguments: nil)
  }

  // MARK: - Channel

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "authStatus":
      result(AuthorizationCenter.shared.authorizationStatus == .approved)

    case "requestAuth":
      Task { @MainActor in
        do {
          try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
        } catch {}
        result(AuthorizationCenter.shared.authorizationStatus == .approved)
      }

    case "notifStatus":
      UNUserNotificationCenter.current().getNotificationSettings { settings in
        let s = settings.authorizationStatus
        DispatchQueue.main.async {
          result(s == .notDetermined ? "unknown" : (s == .denied ? "denied" : "allowed"))
        }
      }

    case "requestNotifs":
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
        DispatchQueue.main.async { result(ok) }
      }

    case "setShields":
      let specs = (args["shields"] as? [[String: Any]] ?? []).compactMap(Self.spec)
      OruvCore.saveShields(specs)
      var rt = OruvCore.loadRuntime()
      if let allow = args["allowOneMinute"] as? Bool { rt.allowOneMinute = allow }
      OruvCore.saveRuntime(rt)
      if !UserDefaults.standard.bool(forKey: retiredKey) {
        OruvCore.retireLegacy()
        UserDefaults.standard.set(true, forKey: retiredKey)
      }
      OruvCore.syncScheduleMonitors()
      OruvCore.reconcile()
      OruvCore.noteWindows()
      var out: [String: Any] = [:]
      for s in specs { out[s.id] = Self.summary(OruvCore.loadSelection(s.id)) }
      result(out)

    case "selection":
      result(Self.summary(OruvCore.loadSelection(args["shieldId"] as? String ?? "")))

    case "pickApps":
      let id = args["shieldId"] as? String ?? ""
      let keepExisting = args["keepExisting"] as? Bool ?? false
      let title = args["title"] as? String ?? "Apps to block"
      let style = PickerStyle(
        note: args["note"] as? String,
        wantsAll: args["wantsAll"] as? Bool ?? false,
        accent: (args["accent"] as? NSNumber).map { Color(argb: $0.intValue) } ?? .accentColor)
      presentPicker(shieldId: id, title: title, keepExisting: keepExisting, style: style, result: result)

    case "importLegacySelection":
      // Once per phone: the old app's one Screen Time selection becomes the
      // apps of the shields converted from its schedules (and of the Quick
      // shield, if that has none). Returns the shields it filled.
      let ids = args["shieldIds"] as? [String] ?? []
      var out: [String: Any] = [:]
      for (id, sel) in Self.importLegacySelection(into: ids) { out[id] = Self.summary(sel) }
      if !out.isEmpty {
        OruvCore.syncScheduleMonitors()
        OruvCore.reconcile()
      }
      result(out)

    case "copySelection":
      if let from = args["from"] as? String, let to = args["to"] as? String {
        OruvCore.saveSelection(to, OruvCore.loadSelection(from))
        OruvCore.reconcile()
        result(Self.summary(OruvCore.loadSelection(to)))
      } else {
        result(nil)
      }

    case "deleteShield":
      if let id = args["shieldId"] as? String {
        OruvCore.clear(id)
        OruvCore.remove(OruvCore.selectionFile(id))
        OruvCore.saveShields(OruvCore.loadShields().filter { $0.id != id })
        OruvCore.syncScheduleMonitors()
        OruvCore.reconcile()
      }
      result(true)

    case "startSession":
      guard let sid = args["sessionId"] as? String,
            let shieldId = args["shieldId"] as? String,
            let minutes = args["minutes"] as? Int else {
        result(FlutterError(code: "args", message: "sessionId, shieldId and minutes are needed", details: nil))
        return
      }
      let startMs = args["startMs"] as? Double
      let start = startMs.map { Date(timeIntervalSince1970: $0 / 1000) } ?? Date()
      let session = OruvCore.Session(
        id: sid, shieldId: shieldId, start: start,
        end: start.addingTimeInterval(Double(minutes) * 60),
        strict: args["strict"] as? Bool ?? true)
      var rt = OruvCore.loadRuntime()
      rt.session = session
      rt.breakUntil = nil
      OruvCore.saveRuntime(rt)
      OruvCore.cancelWake(OruvCore.resumeActivity)
      OruvCore.reconcile()
      OruvCore.scheduleWake(OruvCore.sessionActivity, until: session.end)
      result(Self.runtime())

    case "endSession":
      var rt = OruvCore.loadRuntime()
      rt.session = nil
      rt.breakUntil = nil
      OruvCore.saveRuntime(rt)
      OruvCore.cancelWake(OruvCore.sessionActivity)
      OruvCore.cancelWake(OruvCore.resumeActivity)
      OruvCore.reconcile()
      result(Self.runtime())

    case "startBreak":
      var rt = OruvCore.loadRuntime()
      if rt.session?.strict == true {
        result(FlutterError(code: "strict", message: "Strict shields have no breaks", details: nil))
        return
      }
      let until = Date().addingTimeInterval(Double(args["minutes"] as? Int ?? 5) * 60)
      rt.breakUntil = until
      OruvCore.saveRuntime(rt)
      OruvCore.reconcile()
      OruvCore.scheduleWake(OruvCore.resumeActivity, until: until)
      result(Self.runtime())

    case "endBreak":
      var rt = OruvCore.loadRuntime()
      rt.breakUntil = nil
      OruvCore.saveRuntime(rt)
      OruvCore.cancelWake(OruvCore.resumeActivity)
      OruvCore.reconcile()
      result(Self.runtime())

    case "runtime":
      OruvCore.reconcile()
      result(Self.runtime())

    case "events":
      result(OruvCore.loadEvents().map(Self.eventMap))

    case "ackEvents":
      OruvCore.dropEvents(ids: Set(args["ids"] as? [String] ?? []))
      result(true)

    case "setChallenges":
      let list = (args["challenges"] as? [[String: Any]] ?? []).compactMap { m -> OruvCore.ChallengeSpec? in
        guard let id = m["id"] as? String, let title = m["title"] as? String,
              let started = m["startedOn"] as? Double else { return nil }
        return OruvCore.ChallengeSpec(
          id: id, title: title, shieldId: m["shieldId"] as? String,
          startedOn: Date(timeIntervalSince1970: started / 1000), nudge: m["nudge"] as? String)
      }
      OruvCore.saveChallenges(list)
      OruvCore.syncChallengeMonitors()
      result(true)

    case "setChallengeNotifs":
      // Replaces every scheduled challenge reminder with this list.
      let items = args["items"] as? [[String: Any]] ?? []
      let center = UNUserNotificationCenter.current()
      center.getPendingNotificationRequests { pending in
        let old = pending.map(\.identifier).filter { $0.hasPrefix("oruv.ch.") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        for m in items {
          guard let id = m["id"] as? String, let at = m["at"] as? Double,
                let title = m["title"] as? String, let body = m["body"] as? String,
                at > Date().timeIntervalSince1970 * 1000 else { continue }
          OruvCore.notify(id: id, title: title, body: body, at: Date(timeIntervalSince1970: at / 1000))
        }
        DispatchQueue.main.async { result(true) }
      }

    case "setNudge":
      // Doomscroll alerts on or off. Returns whether the monitor runs
      // (false when no apps are picked).
      let on = args["on"] as? Bool ?? false
      if on, args["restart"] as? Bool == false, OruvCore.nudgeOn,
         DeviceActivityCenter().activities.contains(OruvCore.nudgeActivity) {
        OruvCore.ensureNudgeMonitor()
        result(true)
        return
      }
      OruvCore.nudgeOn = on
      result(OruvCore.syncNudgeMonitor())

    case "showScreenTime":
      presentScreenTime()
      result(true)

    case "requestReview":
      // Apple's rating pop-up. iOS decides whether it actually shows: at
      // most 3 times a year per person, never in TestFlight, and in builds
      // from Xcode it shows but can't submit.
      if let scene = UIApplication.shared.connectedScenes
        .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene {
        SKStoreReviewController.requestReview(in: scene)
        result(true)
      } else {
        result(false)
      }

    case "resetLocal":
      for s in OruvCore.loadShields() { OruvCore.clear(s.id); OruvCore.remove(OruvCore.selectionFile(s.id)) }
      OruvCore.saveShields([])
      OruvCore.saveRuntime(OruvCore.Runtime())
      OruvCore.remove("events.json")
      OruvCore.saveChallenges([])
      OruvCore.remove(OruvCore.selectionFile(OruvCore.detoxSelection))
      OruvCore.remove(OruvCore.selectionFile(OruvCore.morningsSelection))
      OruvCore.nudgeOn = false
      OruvCore.remove(OruvCore.selectionFile(OruvCore.nudgeSelection))
      OruvCore.syncNudgeMonitor()
      OruvCore.syncChallengeMonitors()
      UNUserNotificationCenter.current().getPendingNotificationRequests { pending in
        UNUserNotificationCenter.current().removePendingNotificationRequests(
          withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("oruv.ch") })
      }
      OruvCore.syncScheduleMonitors()
      OruvCore.cancelWake(OruvCore.sessionActivity)
      OruvCore.cancelWake(OruvCore.resumeActivity)
      result(true)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Screen time page

  private func presentScreenTime() {
    guard #available(iOS 16.0, *), var top = controller as UIViewController? else { return }
    while let next = top.presentedViewController { top = next }
    weak var host: UIHostingController<ScreenTimeScreen>?
    let vc = UIHostingController(rootView: ScreenTimeScreen(onClose: { host?.dismiss(animated: true) }))
    vc.modalPresentationStyle = .fullScreen
    vc.view.backgroundColor = .white
    host = vc
    top.present(vc, animated: true)
  }

  // MARK: - Picker

  private func presentPicker(shieldId: String, title: String, keepExisting: Bool, style: PickerStyle,
                             result: @escaping FlutterResult) {
    guard var top = controller as UIViewController? else { result(nil); return }
    while let next = top.presentedViewController { top = next }
    let initial = OruvCore.loadSelection(shieldId)
    var host: UIHostingController<PickerSheet>?
    var finished = false
    let finish: (FamilyActivitySelection?) -> Void = { picked in
      guard !finished else { return }
      finished = true
      host?.dismiss(animated: true)
      guard var sel = picked else { result(nil); return }
      if keepExisting {
        // Strict shield running: apps can be added, never removed.
        sel.applicationTokens.formUnion(initial.applicationTokens)
        sel.categoryTokens.formUnion(initial.categoryTokens)
        sel.webDomainTokens.formUnion(initial.webDomainTokens)
      }
      OruvCore.saveSelection(shieldId, sel)
      OruvCore.reconcile()
      result(Self.summary(sel))
    }
    let view = PickerSheet(selection: initial, title: title, style: style, onDone: { finish($0) }, onCancel: { finish(nil) })
    let vc = UIHostingController(rootView: view)
    vc.modalPresentationStyle = .pageSheet
    vc.presentationController?.delegate = DismissWatcher.shared
    DismissWatcher.shared.onDismiss = { finish(nil) }
    host = vc
    top.present(vc, animated: true)
  }

  // MARK: - Encoding

  static func spec(_ m: [String: Any]) -> OruvCore.ShieldSpec? {
    guard let id = m["id"] as? String, let name = m["name"] as? String else { return nil }
    let color = (m["color"] as? NSNumber)?.uint32Value ?? 0xFF1273EB
    return OruvCore.ShieldSpec(
      id: id, name: name, color: color,
      kind: m["kind"] as? String ?? "scheduled",
      strict: m["strict"] as? Bool ?? true,
      enabled: m["enabled"] as? Bool ?? true,
      startMinute: m["startMinute"] as? Int,
      endMinute: m["endMinute"] as? Int,
      days: m["days"] as? [Int] ?? [1, 2, 3, 4, 5, 6, 7])
  }

  private static let legacyImportedKey = "oruv.v2.legacySelectionImported"

  /// The old app (ScreenTimeManager in AppDelegate.swift) kept its picks in
  /// the app group's root, not in OruvCore's v2 folder.
  private static func legacySelection() -> FamilyActivitySelection? {
    var data: Data?
    if let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: OruvCore.appGroupId) {
      let url = base.appendingPathComponent("family_activity_selection.plist")
      NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: .withoutChanges, error: nil) {
        data = try? Data(contentsOf: $0)
      }
    }
    data = data
      ?? OruvCore.defaults?.data(forKey: "oruv_family_activity_selection")
      ?? UserDefaults.standard.data(forKey: "oruv_family_activity_selection")
    guard let data, let sel = try? PropertyListDecoder().decode(FamilyActivitySelection.self, from: data),
          !(sel.applicationTokens.isEmpty && sel.categoryTokens.isEmpty && sel.webDomainTokens.isEmpty)
    else { return nil }
    return sel
  }

  /// Copies the old app's selection into each of `ids` that has nothing
  /// picked yet. Runs once per phone; later calls do nothing.
  static func importLegacySelection(into ids: [String]) -> [String: FamilyActivitySelection] {
    guard let d = OruvCore.defaults, !d.bool(forKey: legacyImportedKey) else { return [:] }
    d.set(true, forKey: legacyImportedKey)
    guard let legacy = legacySelection() else {
      OruvCore.log("legacy import: no old selection")
      return [:]
    }
    var filled: [String: FamilyActivitySelection] = [:]
    for id in ids {
      let cur = OruvCore.loadSelection(id)
      guard cur.applicationTokens.isEmpty && cur.categoryTokens.isEmpty && cur.webDomainTokens.isEmpty
      else { continue }
      OruvCore.saveSelection(id, legacy)
      filled[id] = legacy
    }
    OruvCore.log("legacy import: filled \(filled.count) of \(ids.count) shields")
    return filled
  }

  static func summary(_ sel: FamilyActivitySelection) -> [String: Any] {
    [
      "apps": sel.applicationTokens.compactMap { OruvCore.encodeToken($0) }.sorted(),
      "categories": sel.categoryTokens.compactMap { OruvCore.encodeToken($0) }.sorted(),
      "domains": sel.webDomainTokens.count,
    ]
  }

  static func ms(_ d: Date?) -> Any { d.map { $0.timeIntervalSince1970 * 1000 } ?? NSNull() }

  static func runtime() -> [String: Any] {
    let rt = OruvCore.loadRuntime()
    var out: [String: Any] = [
      "breakUntil": ms(rt.breakUntil),
      "passUntil": ms(rt.passUntil),
      "active": Array(OruvCore.activeShields().keys),
    ]
    if let s = rt.session {
      out["session"] = [
        "id": s.id, "shieldId": s.shieldId, "strict": s.strict,
        "start": ms(s.start), "end": ms(s.end),
      ]
    }
    return out
  }

  static func eventMap(_ e: OruvCore.Event) -> [String: Any] {
    [
      "id": e.id, "type": e.type, "at": ms(e.at),
      "shieldId": e.shieldId ?? NSNull(), "sessionId": e.sessionId ?? NSNull(),
      "outcome": e.outcome ?? NSNull(), "token": e.token ?? NSNull(),
      "challengeId": e.challengeId ?? NSNull(),
    ]
  }
}

/// Swipe-to-dismiss counts as Cancel.
@available(iOS 16.0, *)
private final class DismissWatcher: NSObject, UIAdaptivePresentationControllerDelegate {
  static let shared = DismissWatcher()
  var onDismiss: (() -> Void)?
  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    onDismiss?()
    onDismiss = nil
  }
}

/// What the picker sheet adds around Apple's list.
struct PickerStyle {
  /// A line above the list (a strict shield's "add, never remove").
  var note: String?
  /// Steer the user to All Apps & Categories: a callout pointing at it,
  /// Apple's header line above it, and a check on Done.
  var wantsAll = false
  var accent: Color = .accentColor
}

/// Apple's picker (its list can't be styled or preset) inside Oruv's own
/// frame: title, buttons, and whatever [PickerStyle] adds.
@available(iOS 16.0, *)
private struct PickerSheet: View {
  @State var selection: FamilyActivitySelection
  let title: String
  let style: PickerStyle
  let onDone: (FamilyActivitySelection) -> Void
  let onCancel: () -> Void
  @State private var askAll = false

  /// Apple has about a dozen categories, and All Apps & Categories selects
  /// every one.
  /// Ten or more is as good as all; fewer means only some apps count.
  private var looksLikeAll: Bool { selection.categoryTokens.count >= 10 }

  var body: some View {
    NavigationView {
      VStack(spacing: 0) {
        if let note = style.note {
          Text(note)
            .font(.footnote.weight(.semibold))
            .foregroundColor(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        if style.wantsAll { callout }
        if style.wantsAll {
          FamilyActivityPicker(headerText: "Start here, so every app counts", selection: $selection)
        } else {
          FamilyActivityPicker(selection: $selection)
        }
      }
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") {
            if style.wantsAll && !looksLikeAll { askAll = true } else { onDone(selection) }
          }.fontWeight(.bold)
        }
      }
    }
    .overlay { if askAll { allAppsDialog } }
    .animation(.easeOut(duration: 0.2), value: askAll)
  }

  /// Shown when Done is tapped without All Apps & Categories. A system alert
  /// can't hold a picture, so this is Oruv's own, with a copy of Apple's row
  /// so the user knows what to look for.
  private var allAppsDialog: some View {
    ZStack {
      Color.black.opacity(0.45).ignoresSafeArea()
      VStack(alignment: .leading, spacing: 14) {
        Text("Only these apps will count")
          .font(.system(size: 20, weight: .bold))
        Text("Time in any other app won’t count toward your morning. Tap this row at the top of the list so every app counts:")
          .font(.system(size: 15))
          .foregroundColor(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        AllAppsRow()
        VStack(spacing: 10) {
          Button { askAll = false } label: {
            Text("Choose All Apps")
              .font(.system(size: 17, weight: .semibold))
              .foregroundColor(.white)
              .frame(maxWidth: .infinity, minHeight: 50)
              .background(Capsule().fill(style.accent))
          }
          Button { onDone(selection) } label: {
            Text("Keep these")
              .font(.system(size: 17, weight: .medium))
              .foregroundColor(.primary)
              .frame(maxWidth: .infinity, minHeight: 50)
              .background(Capsule().fill(Color(.tertiarySystemFill)))
          }
        }
        .padding(.top, 4)
      }
      .padding(22)
      .background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Color(.secondarySystemBackground)))
      .padding(.horizontal, 28)
      .transition(.scale(scale: 0.94).combined(with: .opacity))
    }
  }

  /// A card pointing down at the first row of Apple's list.
  private var callout: some View {
    HStack(alignment: .center, spacing: 12) {
      Image(systemName: "arrow.down.circle.fill")
        .font(.system(size: 26, weight: .bold))
        .foregroundColor(.white)
      VStack(alignment: .leading, spacing: 2) {
        Text("Tap All Apps & Categories")
          .font(.system(size: 16, weight: .heavy))
          .foregroundColor(.white)
        Text("It’s the first row below. One tap and every app counts.")
          .font(.system(size: 13, weight: .semibold))
          .foregroundColor(.white.opacity(0.9))
      }
      Spacer(minLength: 0)
    }
    .padding(14)
    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(style.accent))
    .padding(.horizontal, 16)
    .padding(.top, 8)
    .padding(.bottom, 4)
  }
}

/// A copy of the All Apps & Categories row in Apple's picker: the empty
/// selection circle, the icon and the label, at Apple's sizes.
@available(iOS 16.0, *)
private struct AllAppsRow: View {
  var body: some View {
    HStack(spacing: 14) {
      Circle()
        .strokeBorder(Color(.tertiaryLabel), lineWidth: 2)
        .frame(width: 26, height: 26)
      AllAppsIcon()
        .frame(width: 28, height: 28)
      Text("All Apps & Categories")
        .font(.system(size: 17))
        .foregroundColor(.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 13)
    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(.tertiarySystemBackground)))
    .accessibilityElement(children: .combine)
  }
}

/// Apple's All Apps & Categories icon, redrawn: a blue diamond over a pink
/// and a yellow chevron. Apple doesn't offer it as a symbol, so it's traced
/// from the picker on a 36-point grid.
struct AllAppsIcon: View {
  static let blue = Color(red: 0x4A / 255, green: 0xA3 / 255, blue: 0xE8 / 255)
  static let pink = Color(red: 0xEE / 255, green: 0x5B / 255, blue: 0x8E / 255)
  static let yellow = Color(red: 0xF9 / 255, green: 0xBC / 255, blue: 0x1E / 255)

  var body: some View {
    Canvas { ctx, size in
      let u = min(size.width, size.height) / 36
      let ox = (size.width - 36 * u) / 2, oy = (size.height - 36 * u) / 2
      func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * u, y: oy + (y + 0.4) * u) }

      var top = Path()
      top.move(to: p(2.2, 7.4))
      top.addLine(to: p(18, 1.6))
      top.addLine(to: p(33.8, 7.4))
      top.addLine(to: p(18, 13.2))
      top.closeSubpath()
      ctx.fill(top, with: .color(Self.blue))
      ctx.stroke(top, with: .color(Self.blue), style: StrokeStyle(lineWidth: 4.2 * u, lineJoin: .round))

      // Arms with the diamond's slope, joined by a curve that keeps it.
      let k: CGFloat = 4.6 / 11.6
      for (y, color) in [(CGFloat(17.9), Self.pink), (CGFloat(27.7), Self.yellow)] {
        var v = Path()
        v.move(to: p(2.4, y))
        v.addLine(to: p(14, y + 4.6))
        v.addCurve(to: p(22, y + 4.6), control1: p(16, y + 4.6 + 2 * k), control2: p(20, y + 4.6 + 2 * k))
        v.addLine(to: p(33.6, y))
        ctx.stroke(v, with: .color(color), style: StrokeStyle(lineWidth: 4.4 * u, lineCap: .round, lineJoin: .round))
      }
    }
    .accessibilityHidden(true)
  }
}

// MARK: - Token icon platform view

@available(iOS 16.0, *)
struct TokenIconView: View {
  let token: String
  let isCategory: Bool

  var body: some View {
    GeometryReader { geo in
      Group {
        if isCategory, let t = OruvCore.decodeCategoryToken(token) {
          Label(t).labelStyle(.iconOnly)
        } else if let t = OruvCore.decodeAppToken(token) {
          Label(t).labelStyle(.iconOnly)
        } else {
          Image(systemName: "app.fill").foregroundColor(.gray)
        }
      }
      // Label icons draw at a fixed size; scale them to fill the tile.
      .scaleEffect(geo.size.width / 30)
      .frame(width: geo.size.width, height: geo.size.height)
    }
    .ignoresSafeArea()
  }
}

extension Color {
  init(argb: Int) {
    self.init(.sRGB,
              red: Double((argb >> 16) & 0xFF) / 255,
              green: Double((argb >> 8) & 0xFF) / 255,
              blue: Double(argb & 0xFF) / 255,
              opacity: Double((argb >> 24) & 0xFF) / 255)
  }
  static let oruvInk = Color(argb: 0xFF1B2433)
}

/// One app icon plus its lock / count badges. The badges are drawn here, not
/// by Flutter: anything Flutter paints over a native view needs an extra
/// layer every frame, which made home stutter. `pad` is the room around the
/// icon (the view is that much larger on every side) for the badges.
@available(iOS 16.0, *)
struct TokenTileView: View {
  let token: String
  let isCategory: Bool
  let size: CGFloat
  let radius: CGFloat
  let pad: CGFloat
  let locked: Bool
  let badge: Int?
  @State private var shown = false

  var body: some View {
    ZStack {
      TokenIconView(token: token, isCategory: isCategory)
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .frame(maxWidth: .infinity, maxHeight: .infinity)

      if locked {
        Circle()
          .fill(Color.oruvInk)
          .overlay(Image(systemName: "lock.fill")
            .font(.system(size: size * 0.2, weight: .bold))
            .foregroundColor(.white))
          .overlay(Circle().stroke(Color.white, lineWidth: 2))
          .frame(width: size * 0.48, height: size * 0.48)
          .scaleEffect(shown ? 1 : 0)
          .padding(.trailing, pad - size * 0.14)
          .padding(.bottom, pad - size * 0.14)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
      } else if let badge {
        Text("\(badge)")
          .font(.system(size: 10, weight: .black, design: .rounded))
          .foregroundColor(.white)
          .padding(.horizontal, 5)
          .padding(.vertical, 1)
          .background(Capsule().fill(Color(argb: 0xFFFF3B30)))
          .overlay(Capsule().stroke(Color.white, lineWidth: 1.5))
          .fixedSize()
          .scaleEffect(shown ? 1 : 0)
          .padding(.trailing, pad - size * 0.12)
          .padding(.top, pad - size * 0.12)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
      }
    }
    .frame(width: size + pad * 2, height: size + pad * 2)
    .ignoresSafeArea()
    .onAppear {
      withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { shown = true }
    }
  }
}

@available(iOS 16.0, *)
private final class TokenIconPlatformView: NSObject, FlutterPlatformView {
  private let host: UIViewController

  init(frame: CGRect, args: Any?) {
    let p = args as? [String: Any] ?? [:]
    let token = p["token"] as? String ?? ""
    let isCategory = p["category"] as? Bool ?? false
    let pad = CGFloat(p["pad"] as? Double ?? 0)
    let radius = CGFloat(p["radius"] as? Double ?? 0)
    if pad > 0 {
      host = UIHostingController(rootView: TokenTileView(
        token: token, isCategory: isCategory,
        size: CGFloat(p["size"] as? Double ?? 30), radius: radius, pad: pad,
        locked: p["locked"] as? Bool ?? false, badge: p["badge"] as? Int))
    } else {
      let h = UIHostingController(rootView: TokenIconView(token: token, isCategory: isCategory))
      // Rounded here rather than with a Flutter clip: Flutter clips native
      // views with a mask it redraws every frame, which adds up across home.
      if radius > 0 {
        h.view.layer.cornerRadius = radius
        h.view.layer.cornerCurve = .continuous
        h.view.layer.masksToBounds = true
      }
      host = h
    }
    if #available(iOS 16.4, *) { (host as? UIHostingController<TokenTileView>)?.safeAreaRegions = [] }
    if #available(iOS 16.4, *) { (host as? UIHostingController<TokenIconView>)?.safeAreaRegions = [] }
    host.view.frame = frame
    host.view.backgroundColor = .clear
    host.view.isUserInteractionEnabled = false
    super.init()
  }

  func view() -> UIView { host.view }
}

/// A row of overlapping app icons with rings (Flutter's AppStack) as one
/// native view, so Flutter never draws a ring over a native icon.
@available(iOS 16.0, *)
private struct TokenStackView: View {
  let tokens: [String]
  let categories: [Bool]
  let size: CGFloat
  let step: CGFloat
  let ring: Color
  let extra: Int

  var body: some View {
    ZStack(alignment: .topLeading) {
      ForEach(Array(tokens.enumerated()), id: \.offset) { i, t in
        TokenIconView(token: t, isCategory: i < categories.count && categories[i])
          .frame(width: size, height: size)
          .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
          .padding(2)
          .background(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(ring))
          .offset(x: CGFloat(i) * step)
      }
      if extra > 0 {
        Text("+\(extra)")
          .font(.system(size: size * 0.38, weight: .black, design: .rounded))
          .foregroundColor(Color(argb: 0xFF4E5A6B))
          .frame(width: size + 4, height: size + 4)
          .background(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(Color(argb: 0xFFE9EEF5)))
          .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).stroke(ring, lineWidth: 2))
          .offset(x: CGFloat(tokens.count) * step)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .ignoresSafeArea()
  }
}

@available(iOS 16.0, *)
private final class TokenStackPlatformView: NSObject, FlutterPlatformView {
  private let host: UIHostingController<TokenStackView>

  init(frame: CGRect, args: Any?) {
    let p = args as? [String: Any] ?? [:]
    host = UIHostingController(rootView: TokenStackView(
      tokens: p["tokens"] as? [String] ?? [],
      categories: p["categories"] as? [Bool] ?? [],
      size: CGFloat(p["size"] as? Double ?? 30),
      step: CGFloat(p["step"] as? Double ?? 20),
      ring: Color(argb: p["ring"] as? Int ?? 0xFFFFFFFF),
      extra: p["extra"] as? Int ?? 0))
    if #available(iOS 16.4, *) { host.safeAreaRegions = [] }
    host.view.frame = frame
    host.view.backgroundColor = .clear
    host.view.isUserInteractionEnabled = false
    super.init()
  }

  func view() -> UIView { host.view }
}

@available(iOS 16.0, *)
private final class TokenStackFactory: NSObject, FlutterPlatformViewFactory {
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    TokenStackPlatformView(frame: frame, args: args)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

@available(iOS 16.0, *)
/// Home's "Screen time" card body: today's total and the last 7 days,
/// drawn by the report extension (the only place iOS lets that data go).
@available(iOS 16.0, *)
struct ScreenTimeCardView: View {
  let filter: DeviceActivityFilter = {
    let cal = Calendar.current
    let today = cal.startOfDay(for: Date())
    let start = cal.date(byAdding: .day, value: -6, to: today) ?? today
    let end = cal.date(byAdding: .day, value: 1, to: today) ?? Date()
    return DeviceActivityFilter(
      segment: .daily(during: DateInterval(start: start, end: end)),
      users: .all,
      devices: .init([.iPhone]))
  }()

  var body: some View {
    DeviceActivityReport(DeviceActivityReport.Context("OruvHomeCard"), filter: filter)
      .background(Color.clear)
      .allowsHitTesting(false)
      .ignoresSafeArea()
  }
}

@available(iOS 16.0, *)
private final class ScreenTimeCardPlatformView: NSObject, FlutterPlatformView {
  private let host: UIHostingController<ScreenTimeCardView>

  init(frame: CGRect) {
    host = UIHostingController(rootView: ScreenTimeCardView())
    // Home scrolls this view past the notch and home-bar areas. Without this,
    // each scroll frame changes its safe area, SwiftUI lays it out again and
    // the report extension redraws: that made home stutter.
    if #available(iOS 16.4, *) { host.safeAreaRegions = [] }
    host.view.frame = frame
    host.view.backgroundColor = .clear
    host.view.isOpaque = false
    host.view.isUserInteractionEnabled = false
    super.init()
  }

  func view() -> UIView { host.view }
}

@available(iOS 16.0, *)
private final class ScreenTimeCardFactory: NSObject, FlutterPlatformViewFactory {
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    ScreenTimeCardPlatformView(frame: frame)
  }
}

/// The Screen time page, opened from home's card. It is fully native so the
/// report (drawn by the extension) scrolls like any iOS list; inside a
/// Flutter page, Flutter had to pass each touch along and many drags were lost.
/// Both ranges load up front so switching is instant.
@available(iOS 16.0, *)
private struct ScreenTimeScreen: View {
  let onClose: () -> Void
  @State private var week = false
  @Namespace private var pill

  private static let ink = Color(red: 0x1B / 255, green: 0x24 / 255, blue: 0x33 / 255)
  private static let soft = Color(red: 0x4E / 255, green: 0x5A / 255, blue: 0x6B / 255)
  private static let field = Color(red: 0xF4 / 255, green: 0xF6 / 255, blue: 0xFA / 255)
  private static let button = Color(red: 0xF1 / 255, green: 0xF4 / 255, blue: 0xF8 / 255)
  private static let blue = Color(red: 0x12 / 255, green: 0x73 / 255, blue: 0xEB / 255)

  private static func filter(week: Bool) -> DeviceActivityFilter {
    let cal = Calendar.current
    let today = cal.startOfDay(for: Date())
    let end = cal.date(byAdding: .day, value: 1, to: today) ?? Date()
    if week {
      let start = cal.date(byAdding: .day, value: -6, to: today) ?? today
      return DeviceActivityFilter(
        segment: .daily(during: DateInterval(start: start, end: end)),
        users: .all, devices: .init([.iPhone]))
    }
    return DeviceActivityFilter(
      segment: .hourly(during: DateInterval(start: today, end: end)),
      users: .all, devices: .init([.iPhone]))
  }

  private let todayFilter = Self.filter(week: false)
  private let weekFilter = Self.filter(week: true)

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Button(action: onClose) {
          Image(systemName: "arrow.left")
            .font(.system(size: 17, weight: .bold))
            .foregroundColor(Self.ink)
            .frame(width: 36, height: 36)
            .background(Circle().fill(Self.button))
        }
        Text("Screen time")
          .font(.system(size: 20, weight: .black, design: .rounded))
          .foregroundColor(Self.ink)
        Spacer()
      }
      .padding(.horizontal, 14)
      .padding(.top, 8)

      HStack(spacing: 0) {
        segment("Today", on: !week) { week = false }
        segment("This week", on: week) { week = true }
      }
      .padding(3)
      .frame(height: 40)
      .background(Capsule().fill(Self.field))
      .padding(.horizontal, 20)
      .padding(.top, 16)
      .padding(.bottom, 14)

      ZStack {
        ProgressView()
        report(week: false)
        report(week: true)
      }
    }
    .background(Color.white.ignoresSafeArea())
  }

  private func report(week w: Bool) -> some View {
    DeviceActivityReport(DeviceActivityReport.Context("OruvScreenTimeDetail"),
                         filter: w ? weekFilter : todayFilter)
      .opacity(week == w ? 1 : 0)
      .allowsHitTesting(week == w)
  }

  private func segment(_ label: String, on: Bool, tap: @escaping () -> Void) -> some View {
    Button {
      withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { tap() }
    } label: {
      Text(label)
        .font(.system(size: 13.5, weight: .black, design: .rounded))
        .foregroundColor(on ? Self.blue : Self.soft)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
          if on {
            Capsule().fill(Color.white)
              .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
              .matchedGeometryEffect(id: "pill", in: pill)
          }
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

private final class TokenIconFactory: NSObject, FlutterPlatformViewFactory {
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    TokenIconPlatformView(frame: frame, args: args)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}
#endif
