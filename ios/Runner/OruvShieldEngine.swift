// OruvShieldEngine.swift
//
// The redesign's bridge to Screen Time: the `oruv/shields` method channel,
// the per-shield app picker and the `oruv/token_icon` platform view.
// Blocking rules live in OruvShieldCore.swift, shared with the extensions.

import Flutter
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
      registrar.register(ScreenTimeCardFactory(), withId: "oruv/screen_time_card")
    }
  }

  func didBecomeActive() {
    OruvCore.reconcile()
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
      var out: [String: Any] = [:]
      for s in specs { out[s.id] = Self.summary(OruvCore.loadSelection(s.id)) }
      result(out)

    case "selection":
      result(Self.summary(OruvCore.loadSelection(args["shieldId"] as? String ?? "")))

    case "pickApps":
      let id = args["shieldId"] as? String ?? ""
      let keepExisting = args["keepExisting"] as? Bool ?? false
      let title = args["title"] as? String ?? "Apps to block"
      presentPicker(shieldId: id, title: title, keepExisting: keepExisting, result: result)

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

    case "showScreenTime":
      presentScreenTime()
      result(true)

    case "resetLocal":
      for s in OruvCore.loadShields() { OruvCore.clear(s.id); OruvCore.remove(OruvCore.selectionFile(s.id)) }
      OruvCore.saveShields([])
      OruvCore.saveRuntime(OruvCore.Runtime())
      OruvCore.remove("events.json")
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

  private func presentPicker(shieldId: String, title: String, keepExisting: Bool, result: @escaping FlutterResult) {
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
    let view = PickerSheet(selection: initial, title: title, lockedNote: keepExisting, onDone: { finish($0) }, onCancel: { finish(nil) })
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

@available(iOS 16.0, *)
private struct PickerSheet: View {
  @State var selection: FamilyActivitySelection
  let title: String
  let lockedNote: Bool
  let onDone: (FamilyActivitySelection) -> Void
  let onCancel: () -> Void

  var body: some View {
    NavigationView {
      VStack(spacing: 0) {
        if lockedNote {
          Text("Strict shield is on: you can add apps, but not remove them.")
            .font(.footnote.weight(.semibold))
            .foregroundColor(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        FamilyActivityPicker(selection: $selection)
      }
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { onDone(selection) }.fontWeight(.bold)
        }
      }
    }
  }
}

// MARK: - Token icon platform view

@available(iOS 16.0, *)
private struct TokenIconView: View {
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

@available(iOS 16.0, *)
private final class TokenIconPlatformView: NSObject, FlutterPlatformView {
  private let host: UIHostingController<TokenIconView>

  init(frame: CGRect, args: Any?) {
    let p = args as? [String: Any] ?? [:]
    host = UIHostingController(rootView: TokenIconView(
      token: p["token"] as? String ?? "",
      isCategory: p["category"] as? Bool ?? false))
    if #available(iOS 16.4, *) { host.safeAreaRegions = [] }
    host.view.frame = frame
    host.view.backgroundColor = .clear
    host.view.isUserInteractionEnabled = false
    super.init()
  }

  func view() -> UIView { host.view }
}

@available(iOS 16.0, *)
/// Home's "Screen time" card body: today's total and the last 7 days,
/// drawn by the report extension (the only place iOS lets that data go).
@available(iOS 16.0, *)
private struct ScreenTimeCardView: View {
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
  }
}

@available(iOS 16.0, *)
private final class ScreenTimeCardPlatformView: NSObject, FlutterPlatformView {
  private let host: UIHostingController<ScreenTimeCardView>

  init(frame: CGRect) {
    host = UIHostingController(rootView: ScreenTimeCardView())
    host.view.frame = frame
    host.view.backgroundColor = .clear
    host.view.isOpaque = false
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
