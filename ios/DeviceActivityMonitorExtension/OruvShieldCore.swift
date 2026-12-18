// OruvShieldCore.swift
//
// Shared by the Runner app and the three Screen Time extensions.
// The master copy lives in ios/Shared/. Run ios/Shared/sync_core.sh after
// editing it, which copies it into every target folder.
//
// Model
// - Every shield has its own FamilyActivitySelection and its own named
//   ManagedSettingsStore, so overlapping shields never fight over one store.
// - `reconcile()` is the single place that decides what is blocked right now:
//   the running session, scheduled windows, breaks and "Open for 1 minute"
//   passes. The app and every extension call it after any change.
// - Extensions can't reach the network, so they append events (urges,
//   scheduled windows starting and ending) to events.json. The app uploads
//   and then drains them.

import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings
import UserNotifications

@available(iOS 16.0, *)
enum OruvCore {
  static let appGroupId = "group.app.iftekarhossain.oruv"
  static let storePrefix = "oruv.v2.shield."
  static let schedulePrefix = "oruv.v2.sched."
  static let sessionActivity = DeviceActivityName("oruv.v2.session")
  static let resumeActivity = DeviceActivityName("oruv.v2.resume")
  static let challengePrefix = "oruv.v2.challenge."
  static let detoxId = "detox"
  /// Selection and store for the Doomscroll Detox's social apps.
  static let detoxSelection = "challenge_detox"
  static let detoxWarn = DeviceActivityEvent.Name("warn")
  static let detoxLimit = DeviceActivityEvent.Name("limit")

  // MARK: - Types

  struct ShieldSpec: Codable, Equatable {
    var id: String
    var name: String
    var color: UInt32
    var kind: String  // "quick" | "scheduled"
    var strict: Bool
    var enabled: Bool
    var startMinute: Int?
    var endMinute: Int?
    /// ISO weekdays, 1 = Monday ... 7 = Sunday.
    var days: [Int]

    var isScheduled: Bool { kind == "scheduled" && startMinute != nil && endMinute != nil }

    /// Whether this shield's schedule covers `date`. Overnight windows
    /// (end before start) belong to the day they started on.
    func scheduleCovers(_ date: Date, calendar: Calendar = .current) -> Bool {
      guard enabled, isScheduled, let s = startMinute, let e = endMinute else { return false }
      let now = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
      let today = OruvCore.isoWeekday(date, calendar: calendar)
      let yesterday = today == 1 ? 7 : today - 1
      if s < e { return days.contains(today) && now >= s && now < e }
      if now >= s { return days.contains(today) }
      if now < e { return days.contains(yesterday) }
      return false
    }
  }

  struct Session: Codable, Equatable {
    var id: String
    var shieldId: String
    var start: Date
    var end: Date
    var strict: Bool
  }

  struct Runtime: Codable {
    var session: Session?
    var breakUntil: Date?
    var passUntil: Date?
    var allowOneMinute: Bool = true
  }

  struct Event: Codable {
    var id: String
    var type: String  // "urge" | "sched_start" | "sched_end"
    var at: Date
    var shieldId: String?
    var sessionId: String?
    var outcome: String?  // for urges: "blocked" | "opened_one_minute"
    var token: String?  // base64 ApplicationToken, to show the app's icon
    var challengeId: String?  // for "challenge_limit"
  }

  /// A 10-day challenge the user is on, so extensions can nudge and count.
  struct ChallengeSpec: Codable {
    var id: String
    var title: String
    /// The shield whose window the challenge watches, if any.
    var shieldId: String?
    /// Local midnight of day 1.
    var startedOn: Date
    /// Line for the slip nudge ("Still up? ...").
    var nudge: String?
  }

  // MARK: - Files

  static var dir: URL? {
    guard let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupId)
    else { return nil }
    let url = base.appendingPathComponent("v2", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  /// Every file is mirrored into the app group's UserDefaults. The shield
  /// screen extension is the most locked-down of all and may not be allowed
  /// to coordinate file reads, so it can fall back to these.
  static var defaults: UserDefaults? { UserDefaults(suiteName: appGroupId) }
  private static func mirrorKey(_ name: String) -> String { "oruv.v2.file." + name }

  static func read(_ name: String) -> Data? {
    readFile(name) ?? defaults?.data(forKey: mirrorKey(name))
  }

  private static func readFile(_ name: String) -> Data? {
    guard let url = dir?.appendingPathComponent(name) else { return nil }
    var out: Data?
    NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: .withoutChanges, error: nil) {
      out = try? Data(contentsOf: $0)
    }
    return out
  }

  static func write(_ name: String, _ data: Data) {
    // events.json can grow large and is only read by the app.
    if name != "events.json" { defaults?.set(data, forKey: mirrorKey(name)) }
    guard let url = dir?.appendingPathComponent(name) else { return }
    NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: nil) {
      try? data.write(to: $0, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
  }

  static func remove(_ name: String) {
    defaults?.removeObject(forKey: mirrorKey(name))
    guard let url = dir?.appendingPathComponent(name) else { return }
    NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forDeleting, error: nil) {
      try? FileManager.default.removeItem(at: $0)
    }
  }

  private static let enc: JSONEncoder = {
    let e = JSONEncoder()
    e.dateEncodingStrategy = .millisecondsSince1970
    return e
  }()
  private static let dec: JSONDecoder = {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .millisecondsSince1970
    return d
  }()

  static func loadShields() -> [ShieldSpec] {
    guard let d = read("shields.json") else { return [] }
    return (try? dec.decode([ShieldSpec].self, from: d)) ?? []
  }

  static func saveShields(_ list: [ShieldSpec]) {
    if let d = try? enc.encode(list) { write("shields.json", d) }
  }

  static func loadRuntime() -> Runtime {
    guard let d = read("runtime.json") else { return Runtime() }
    return (try? dec.decode(Runtime.self, from: d)) ?? Runtime()
  }

  static func saveRuntime(_ r: Runtime) {
    if let d = try? enc.encode(r) { write("runtime.json", d) }
  }

  static func selectionFile(_ id: String) -> String {
    "selection-" + id.replacingOccurrences(of: "/", with: "_") + ".plist"
  }

  static func loadSelection(_ id: String) -> FamilyActivitySelection {
    guard let d = read(selectionFile(id)),
          let s = try? PropertyListDecoder().decode(FamilyActivitySelection.self, from: d)
    else { return FamilyActivitySelection() }
    return s
  }

  static func saveSelection(_ id: String, _ sel: FamilyActivitySelection) {
    if let d = try? PropertyListEncoder().encode(sel) { write(selectionFile(id), d) }
  }

  static func loadEvents() -> [Event] {
    guard let d = read("events.json") else { return [] }
    return (try? dec.decode([Event].self, from: d)) ?? []
  }

  /// Urges today, for the shield screen ("3rd time today"). Kept apart
  /// from events.json, which empties as the app uploads it.
  static func urgesToday(_ now: Date = Date()) -> Int {
    defaults?.integer(forKey: urgeKey(now)) ?? 0
  }

  private static func urgeKey(_ d: Date) -> String {
    let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
    return "oruv.v2.urges.\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
  }

  static func appendEvent(_ e: Event) {
    if e.type == "urge", let d = defaults {
      let k = urgeKey(e.at)
      d.set(d.integer(forKey: k) + 1, forKey: k)
    }
    var list = loadEvents()
    list.append(e)
    if list.count > 2000 { list.removeFirst(list.count - 2000) }
    if let d = try? enc.encode(list) { write("events.json", d) }
  }

  /// Removes events the app has uploaded.
  static func dropEvents(ids: Set<String>) {
    let list = loadEvents().filter { !ids.contains($0.id) }
    if let d = try? enc.encode(list) { write("events.json", d) }
  }

  // MARK: - Challenges

  static func loadChallenges() -> [ChallengeSpec] {
    guard let d = read("challenges.json") else { return [] }
    return (try? dec.decode([ChallengeSpec].self, from: d)) ?? []
  }

  static func saveChallenges(_ list: [ChallengeSpec]) {
    if let d = try? enc.encode(list) { write("challenges.json", d) }
  }

  /// "20261218": names a day in notification ids and once-a-day flags.
  static func dayKey(_ d: Date) -> String {
    let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
    return String(format: "%04d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
  }

  /// When the shield's current window started (the day it belongs to).
  static func windowStart(_ sh: ShieldSpec, at now: Date = Date()) -> Date? {
    guard sh.scheduleCovers(now), let s = sh.startMinute else { return nil }
    let cal = Calendar.current
    var d = cal.date(bySettingHour: s / 60, minute: s % 60, second: 0, of: now) ?? now
    if d > now { d = cal.date(byAdding: .day, value: -1, to: d) ?? d }
    return d
  }

  /// 1-based challenge day for a date.
  static func dayNumber(_ c: ChallengeSpec, on d: Date) -> Int {
    let cal = Calendar.current
    return (cal.dateComponents([.day], from: cal.startOfDay(for: c.startedOn), to: cal.startOfDay(for: d)).day ?? 0) + 1
  }

  /// Challenges whose shield window is running now, with that window's start.
  static func challengesInWindow(at now: Date = Date()) -> [(ChallengeSpec, Date)] {
    let shields = loadShields()
    return loadChallenges().compactMap { c in
      guard let id = c.shieldId, let sh = shields.first(where: { $0.id == id }),
            let start = windowStart(sh, at: now) else { return nil }
      let n = dayNumber(c, on: start)
      return (1...10).contains(n) ? (c, start) : nil
    }
  }

  /// Someone used "Open for 1 minute": nudge once per window for each
  /// challenge it breaks, and drop that day's "day done" note.
  static func challengeSlip(at now: Date = Date()) {
    for (c, start) in challengesInWindow(at: now) {
      let key = dayKey(start)
      UNUserNotificationCenter.current().removePendingNotificationRequests(
        withIdentifiers: ["oruv.ch.done.\(c.id).\(key)"])
      let flag = "oruv.v2.nudged.\(c.id).\(key)"
      if defaults?.bool(forKey: flag) == true { continue }
      defaults?.set(true, forKey: flag)
      if let line = c.nudge { notify(id: "oruv.chx.slip.\(c.id).\(key)", title: c.title, body: line) }
    }
  }

  /// The challenge line for the shield screen, e.g. "Day 3 of Lights Out by 11."
  static func challengeLine(for shield: ShieldSpec?, at now: Date = Date()) -> String? {
    guard let shield else { return nil }
    for (c, start) in challengesInWindow(at: now) where c.shieldId == shield.id {
      return "Day \(dayNumber(c, on: start)) of \(c.title)."
    }
    return nil
  }

  // Doomscroll Detox: a daily cap on the user's social apps.

  private static func detoxLockKey(_ d: Date) -> String { "oruv.v2.detoxLocked." + dayKey(d) }

  static func detoxLockedToday(_ now: Date = Date()) -> Bool {
    defaults?.bool(forKey: detoxLockKey(now)) ?? false
  }

  static func lockDetox(at now: Date = Date()) {
    defaults?.set(true, forKey: detoxLockKey(now))
    let sel = loadSelection(detoxSelection)
    let st = store(detoxSelection)
    st.shield.applications = sel.applicationTokens.isEmpty ? nil : sel.applicationTokens
    st.shield.applicationCategories = sel.categoryTokens.isEmpty ? nil : .specific(sel.categoryTokens)
    st.shield.webDomains = sel.webDomainTokens.isEmpty ? nil : sel.webDomainTokens
  }

  static func unlockDetox() { store(detoxSelection).clearAllSettings() }

  /// Whether the detox cap (not a shield) is what's blocking this app.
  static func lockedByDetox(app token: ApplicationToken?, at now: Date = Date()) -> Bool {
    guard detoxLockedToday(now), loadChallenges().contains(where: { $0.id == detoxId }) else { return false }
    if let token, loadSelection(detoxSelection).applicationTokens.contains(token) { return true }
    // Apps inside a picked category don't match by token: if no shield is
    // on, it can only be the detox.
    return activeShields(at: now).isEmpty
  }

  /// One daily monitor for the detox, warning at 25 minutes and locking at 30.
  static func syncChallengeMonitors() {
    let center = DeviceActivityCenter()
    let ours = center.activities.filter { $0.rawValue.hasPrefix(challengePrefix) }
    center.stopMonitoring(ours)
    guard loadChallenges().contains(where: { $0.id == detoxId }) else {
      unlockDetox()
      return
    }
    let sel = loadSelection(detoxSelection)
    guard !(sel.applicationTokens.isEmpty && sel.categoryTokens.isEmpty && sel.webDomainTokens.isEmpty) else { return }
    func event(_ minutes: Int) -> DeviceActivityEvent {
      DeviceActivityEvent(
        applications: sel.applicationTokens,
        categories: sel.categoryTokens,
        webDomains: sel.webDomainTokens,
        threshold: DateComponents(minute: minutes))
    }
    let schedule = DeviceActivitySchedule(
      intervalStart: DateComponents(hour: 0, minute: 0),
      intervalEnd: DateComponents(hour: 23, minute: 59),
      repeats: true)
    try? center.startMonitoring(
      DeviceActivityName(challengePrefix + detoxId), during: schedule,
      events: [detoxWarn: event(25), detoxLimit: event(30)])
    if detoxLockedToday() { lockDetox() } else { unlockDetox() }
  }

  // MARK: - Notifications

  /// Posts a local notification now (or at `at`). Works from extensions too.
  static func notify(id: String, title: String, body: String, at: Date? = nil) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    var trigger: UNNotificationTrigger?
    if let at, at > Date() {
      let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: at)
      trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
    }
    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
  }

  // MARK: - Tokens

  static func encodeToken<T: Encodable>(_ t: T) -> String? {
    (try? PropertyListEncoder().encode(t))?.base64EncodedString()
  }

  static func decodeAppToken(_ s: String) -> ApplicationToken? {
    guard let d = Data(base64Encoded: s) else { return nil }
    return try? PropertyListDecoder().decode(ApplicationToken.self, from: d)
  }

  static func decodeCategoryToken(_ s: String) -> ActivityCategoryToken? {
    guard let d = Data(base64Encoded: s) else { return nil }
    return try? PropertyListDecoder().decode(ActivityCategoryToken.self, from: d)
  }

  // MARK: - Blocking

  static func store(_ id: String) -> ManagedSettingsStore {
    ManagedSettingsStore(named: ManagedSettingsStore.Name(storePrefix + id))
  }

  static func apply(_ id: String) {
    let sel = loadSelection(id)
    let st = store(id)
    st.shield.applications = sel.applicationTokens.isEmpty ? nil : sel.applicationTokens
    st.shield.applicationCategories = sel.categoryTokens.isEmpty ? nil : .specific(sel.categoryTokens)
    st.shield.webDomains = sel.webDomainTokens.isEmpty ? nil : sel.webDomainTokens
  }

  static func clear(_ id: String) {
    store(id).clearAllSettings()
  }

  /// Shield ids that should be blocking at `now`, with whether each is strict.
  static func activeShields(at now: Date = Date()) -> [String: Bool] {
    let rt = loadRuntime()
    var out: [String: Bool] = [:]
    if let s = rt.session, now < s.end { out[s.shieldId] = s.strict }
    for sh in loadShields() where sh.scheduleCovers(now) {
      out[sh.id] = (out[sh.id] ?? false) || sh.strict
    }
    // A break or a one-minute pass lifts everything that isn't strict.
    let lifted = (rt.breakUntil.map { now < $0 } ?? false) || (rt.passUntil.map { now < $0 } ?? false)
    if lifted { out = out.filter { $0.value } }
    return out
  }

  /// Makes every store match `activeShields()`. Safe to call any time.
  @discardableResult
  static func reconcile(at now: Date = Date()) -> [String: Bool] {
    let active = activeShields(at: now)
    var ids = Set(loadShields().map(\.id))
    if let s = loadRuntime().session { ids.insert(s.shieldId) }
    for id in ids {
      if active[id] != nil { apply(id) } else { clear(id) }
    }
    return active
  }

  /// Whether "Open for 1 minute" may be offered right now.
  static func canOfferPass(at now: Date = Date()) -> Bool {
    let rt = loadRuntime()
    guard rt.allowOneMinute else { return false }
    return !activeShields(at: now).values.contains(true)
  }

  /// The shield most likely blocking `token`, for labels and urge records.
  static func shieldBlocking(app token: ApplicationToken?, at now: Date = Date()) -> ShieldSpec? {
    let active = activeShields(at: now)
    let all = loadShields()
    let live = all.filter { active[$0.id] != nil }
    if let token {
      if let hit = live.first(where: { loadSelection($0.id).applicationTokens.contains(token) }) { return hit }
    }
    let rt = loadRuntime()
    if let s = rt.session, now < s.end, let sh = all.first(where: { $0.id == s.shieldId }) { return sh }
    return live.first
  }

  // MARK: - Monitors

  static func isoWeekday(_ date: Date, calendar: Calendar = .current) -> Int {
    let w = calendar.component(.weekday, from: date)  // 1 = Sunday
    return w == 1 ? 7 : w - 1
  }

  /// A one-off monitor whose interval ends at `until`, so the monitor
  /// extension wakes up then even if the app is closed. Apple wants
  /// intervals of at least 15 minutes, so short ones start in the past.
  static func scheduleWake(_ name: DeviceActivityName, until: Date) {
    let center = DeviceActivityCenter()
    center.stopMonitoring([name])
    let now = Date()
    guard until > now else { return }
    let start = min(now, until.addingTimeInterval(-15 * 60 - 5))
    let cal = Calendar.current
    let comps: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
    let schedule = DeviceActivitySchedule(
      intervalStart: cal.dateComponents(comps, from: start),
      intervalEnd: cal.dateComponents(comps, from: until),
      repeats: false
    )
    try? center.startMonitoring(name, during: schedule)
  }

  static func cancelWake(_ name: DeviceActivityName) {
    DeviceActivityCenter().stopMonitoring([name])
  }

  /// Registers one repeating daily monitor per enabled scheduled shield.
  /// Days are checked when the interval starts.
  static func syncScheduleMonitors() {
    let center = DeviceActivityCenter()
    let ours = center.activities.filter { $0.rawValue.hasPrefix(schedulePrefix) }
    center.stopMonitoring(ours)
    for sh in loadShields() where sh.enabled && sh.isScheduled {
      guard let s = sh.startMinute, let e = sh.endMinute else { continue }
      let schedule = DeviceActivitySchedule(
        intervalStart: DateComponents(hour: s / 60, minute: s % 60),
        intervalEnd: DateComponents(hour: e / 60, minute: e % 60),
        repeats: true
      )
      try? center.startMonitoring(DeviceActivityName(schedulePrefix + sh.id), during: schedule)
    }
  }

  /// Stops monitors left behind by the pre-redesign app and clears its store.
  static func retireLegacy() {
    let center = DeviceActivityCenter()
    let legacy = center.activities.filter { !$0.rawValue.hasPrefix("oruv.v2.") }
    if !legacy.isEmpty { center.stopMonitoring(legacy) }
    ManagedSettingsStore().clearAllSettings()
  }

  static func newId() -> String { UUID().uuidString.lowercased() }
}
