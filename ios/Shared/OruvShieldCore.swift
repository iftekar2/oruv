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

import CryptoKit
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
  static let morningsId = "mornings"
  /// Selection for the apps Phone-free Mornings counts (ideally all).
  static let morningsSelection = "challenge_mornings"
  /// Minutes of use that warn, and that miss the day.
  static let detoxWarn = 25, detoxLimit = 30
  static let morningsWarn = 3, morningsLimit = 5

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

  /// Locks the social apps if the detox runs and today's 30 minutes are
  /// gone, and opens them otherwise. Part of `reconcile()`, so any wake
  /// after midnight opens them again.
  static func syncDetoxLock(at now: Date = Date()) {
    if detoxLockedToday(now), loadChallenges().contains(where: { $0.id == detoxId }) {
      lockDetox(at: now)
    } else {
      unlockDetox()
    }
  }

  /// Whether the detox cap (not a shield) is what's blocking this app.
  static func lockedByDetox(app token: ApplicationToken?, at now: Date = Date()) -> Bool {
    guard detoxLockedToday(now), loadChallenges().contains(where: { $0.id == detoxId }) else { return false }
    if let token, loadSelection(detoxSelection).applicationTokens.contains(token) { return true }
    // Apps inside a picked category don't match by token: if no shield is
    // on, it can only be the detox.
    return activeShields(at: now).isEmpty
  }

  /// Bump when the challenge monitors' events change, so phones register
  /// them again.
  private static let challengeMonitorVersion = 5

  /// True the first time it's asked for this challenge, flag and day: for
  /// once-a-day warnings and limits.
  static func takeOnce(_ id: String, _ what: String, _ now: Date = Date()) -> Bool {
    let key = "oruv.v2.ch.\(what).\(id)." + dayKey(now)
    guard defaults?.bool(forKey: key) != true else { return false }
    defaults?.set(true, forKey: key)
    return true
  }

  // MARK: - Usage counters

  // iOS counts a monitor's use from the moment it is registered, so
  // registering again starts over. So Oruv keeps its own record of each
  // counter, and of the minutes it has seen.

  // BEGIN UsageCounter
  struct UsageCounter: Codable, Equatable {
    /// What the monitor was built from. Empty: register it again.
    var sig = ""
    /// The day and time it was registered.
    var registeredDay = ""
    var registeredAt = Date.distantPast
    /// iOS was asked to include use from before `registeredAt`.
    var past = false
    /// Minutes already used that day when it was registered.
    var base = 0
    /// Minutes used on `day`.
    var day = ""
    var used = 0
    /// The last day iOS is known to have it counting.
    var countingDay = ""

    /// Whether it can be left alone. If today's window has opened, iOS must
    /// have started it today (or it was registered since).
    func counting(sig want: String, day today: String, windowStart: Date, now: Date) -> Bool {
      sig == want && (now < windowStart || countingDay == today)
    }

    /// Call just before registering. Minutes seen today carry over.
    mutating func register(sig new: String, day today: String, windowStart: Date, past includePast: Bool, now: Date) {
      if day != today { day = today; used = 0 }
      sig = new
      registeredDay = today
      registeredAt = now
      base = used
      past = includePast && used == 0
      if now >= windowStart { countingDay = today }
    }

    /// iOS reports `mark` minutes of use. Returns today's total, or nil if
    /// it's old news or can't be true yet.
    mutating func record(mark: Int, day today: String, windowStart: Date, now: Date) -> Int? {
      if day != today { day = today; used = 0 }
      let fresh = registeredDay == today
      let from = fresh && !past ? max(registeredAt, windowStart) : windowStart
      // iOS can report time that hasn't passed. Its marks are spent then,
      // so have the app register again.
      guard Double(mark * 60) <= now.timeIntervalSince(from) + 90 else {
        sig = ""
        return nil
      }
      let total = (fresh ? base : 0) + mark
      guard total > used else { return nil }
      used = total
      return total
    }
  }
  // END UsageCounter

  private static func usageKey(_ name: DeviceActivityName) -> String { "oruv.v2.usage." + name.rawValue }

  static func loadUsage(_ name: DeviceActivityName) -> UsageCounter {
    defaults?.data(forKey: usageKey(name)).flatMap { try? JSONDecoder().decode(UsageCounter.self, from: $0) }
      ?? UsageCounter()
  }

  static func saveUsage(_ name: DeviceActivityName, _ u: UsageCounter) {
    if let d = try? JSONEncoder().encode(u) { defaults?.set(d, forKey: usageKey(name)) }
  }

  /// iOS started this counter's interval for today.
  static func markCounting(_ name: DeviceActivityName, at now: Date = Date()) {
    guard name == nudgeActivity || name.rawValue.hasPrefix(challengePrefix) else { return }
    var u = loadUsage(name)
    u.countingDay = dayKey(now)
    saveUsage(name, u)
  }

  private static func noteRegistration(
    _ name: DeviceActivityName, sig: String, windowStart: Date? = nil, past: Bool = false
  ) {
    let now = Date()
    var u = loadUsage(name)
    // The alerts count stretches, not a daily total: nothing carries over.
    if name == nudgeActivity { u.used = 0 }
    u.register(sig: sig, day: dayKey(now), windowStart: windowStart ?? Calendar.current.startOfDay(for: now),
               past: past, now: now)
    saveUsage(name, u)
  }

  private static func forgetRegistration(_ name: DeviceActivityName) {
    var u = loadUsage(name)
    u.sig = ""
    saveUsage(name, u)
  }

  private static func monitorSig(_ selection: Data, _ rest: String) -> String {
    var h = SHA256()
    h.update(data: selection)
    h.update(data: Data(("|" + rest).utf8))
    return h.finalize().map { String(format: "%02x", $0) }.joined()
  }

  /// When a challenge starts counting on `now`'s day.
  private static func usageWindowStart(_ id: String, _ now: Date) -> Date {
    let day = Calendar.current.startOfDay(for: now)
    guard id == morningsId else { return day }
    return Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: day) ?? day
  }

  /// A challenge's counter reached one of its marks ("m12"). Returns the
  /// minutes used today, or nil if there's nothing new.
  static func usageReached(_ event: DeviceActivityEvent.Name, challenge id: String, at now: Date = Date()) -> Int? {
    guard event.rawValue.hasPrefix("m"), let mark = Int(event.rawValue.dropFirst()) else { return nil }
    let name = DeviceActivityName(challengePrefix + id)
    var u = loadUsage(name)
    let total = u.record(mark: mark, day: dayKey(now), windowStart: usageWindowStart(id, now), now: now)
    saveUsage(name, u)
    log("\(id) mark \(mark) -> \(total.map { "\($0) min today" } ?? "ignored")")
    return total
  }

  /// The challenge monitors that count time in picked apps:
  /// - Doomscroll Detox, all day: a warning at 25 minutes, locked at 30.
  /// - Phone-free Mornings, 7 to 9 AM: a warning at 3 minutes, and at 5 the
  ///   morning is missed (nothing is locked).
  static func syncChallengeMonitors() {
    let center = DeviceActivityCenter()
    let running = loadChallenges()
    syncUsageMonitor(detoxId, detoxSelection, from: 0, until: DateComponents(hour: 23, minute: 59),
                     limit: detoxLimit, running: running, center: center)
    syncUsageMonitor(morningsId, morningsSelection, from: 7, until: DateComponents(hour: 9, minute: 0),
                     limit: morningsLimit, running: running, center: center)
    let known: Set<String> = [challengePrefix + detoxId, challengePrefix + morningsId]
    stopMonitors(center.activities.filter { $0.rawValue.hasPrefix(challengePrefix) && !known.contains($0.rawValue) })
    syncDetoxLock()
  }

  /// One daily monitor for challenge [id] over the apps in [selection], with
  /// a mark at every minute up to [limit]. The minutes are saved as they
  /// come in, so registering again carries on from there.
  ///
  /// The app calls this on every open; it only registers when the challenge,
  /// its apps or the marks changed, iOS hasn't started today's count, or iOS
  /// doesn't list it.
  private static func syncUsageMonitor(
    _ id: String, _ selection: String, from startHour: Int, until end: DateComponents,
    limit: Int, running: [ChallengeSpec], center: DeviceActivityCenter
  ) {
    let name = DeviceActivityName(challengePrefix + id)
    func stop() {
      center.stopMonitoring([name])
      forgetRegistration(name)
    }
    guard let c = running.first(where: { $0.id == id }) else { return stop() }
    let sel = loadSelection(selection)
    guard !(sel.applicationTokens.isEmpty && sel.categoryTokens.isEmpty && sel.webDomainTokens.isEmpty),
          let file = read(selectionFile(selection))
    else { return stop() }

    let now = Date()
    let windowStart = usageWindowStart(id, now)
    let sig = monitorSig(file, "\(challengeMonitorVersion)|\(c.startedOn.timeIntervalSince1970)|\(limit)")
    if center.activities.contains(name),
       loadUsage(name).counting(sig: sig, day: dayKey(now), windowStart: windowStart, now: now) { return }

    center.stopMonitoring([name])
    // With no minutes seen yet, ask iOS to include earlier use. Not on the
    // day the user joined: use before joining shouldn't count against Day 1.
    noteRegistration(name, sig: sig, windowStart: windowStart,
                     past: c.startedOn < Calendar.current.startOfDay(for: now))
    let u = loadUsage(name)
    func event(_ minutes: Int) -> DeviceActivityEvent {
      let threshold = DateComponents(hour: minutes / 60, minute: minutes % 60)
      if #available(iOS 17.4, *) {
        return DeviceActivityEvent(
          applications: sel.applicationTokens,
          categories: sel.categoryTokens,
          webDomains: sel.webDomainTokens,
          threshold: threshold,
          includesPastActivity: u.past)
      }
      return DeviceActivityEvent(
        applications: sel.applicationTokens,
        categories: sel.categoryTokens,
        webDomains: sel.webDomainTokens,
        threshold: threshold)
    }
    // iOS may never report marks that earlier use has already passed, so
    // some sit beyond the limit too.
    let marks = Array(1...limit) + Array(stride(from: limit + 5, through: 120, by: 10))
    let events = Dictionary(uniqueKeysWithValues: marks.map { (DeviceActivityEvent.Name("m\($0)"), event($0)) })
    let schedule = DeviceActivitySchedule(
      intervalStart: DateComponents(hour: startHour, minute: 0), intervalEnd: end, repeats: true)
    do {
      try center.startMonitoring(name, during: schedule, events: events)
      log("\(id) monitor set (past: \(u.past); \(u.base) min so far; \(events.count) marks; \(sel.applicationTokens.count) apps, \(sel.categoryTokens.count) categories)")
    } catch {
      forgetRegistration(name)
      log("\(id) monitor failed: \(error)")
    }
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
    syncDetoxLock(at: now)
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

  /// Stops these monitors. Always use this for lists: iOS takes an empty
  /// list to mean every monitor, which once wiped all of Oruv's wake-ups
  /// and counters each time the app opened.
  static func stopMonitors(_ names: [DeviceActivityName]) {
    guard !names.isEmpty else { return }
    DeviceActivityCenter().stopMonitoring(names)
  }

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

  // Two layers wake Oruv when a scheduled window starts or ends, both set
  // by the app and neither needing the extension to set the next one:
  // - a daily repeating monitor per window ("oruv.v2.sched.<start>-<end>")
  // - one-off ones at the next few boundaries ("oruv.v2.tick.<unix seconds>")
  //
  // The monitor extension must not call DeviceActivityCenter from its
  // callbacks: it stalled there for almost 3 minutes.

  static let tickPrefix = "oruv.v2.tick."

  /// Length of a window in minutes; overnight windows wrap past midnight.
  static func windowLength(_ sh: ShieldSpec) -> Int {
    guard let s = sh.startMinute, let e = sh.endMinute else { return 0 }
    return ((e - s) % 1440 + 1440) % 1440
  }

  /// The next `count` moments after `now` when any enabled scheduled
  /// shield's window starts or ends.
  static func nextBoundaries(after now: Date, count: Int) -> [Date] {
    let cal = Calendar.current
    let today = cal.startOfDay(for: now)
    var out = Set<Date>()
    for sh in loadShields() where sh.enabled && sh.isScheduled {
      guard let s = sh.startMinute, windowLength(sh) > 0 else { continue }
      for offset in -1...8 {
        guard let day = cal.date(byAdding: .day, value: offset, to: today),
              sh.days.contains(isoWeekday(day, calendar: cal)),
              let start = cal.date(byAdding: .minute, value: s, to: day) else { continue }
        out.insert(start)
        out.insert(start.addingTimeInterval(Double(windowLength(sh)) * 60))
      }
    }
    return Array(out.filter { $0 > now.addingTimeInterval(1) }.sorted().prefix(count))
  }

  /// When a tick wakes, from its name.
  static func tickTarget(_ name: String) -> Date? {
    guard name.hasPrefix(tickPrefix), let t = Double(name.dropFirst(tickPrefix.count)) else { return nil }
    return Date(timeIntervalSince1970: t)
  }

  /// Keeps one-off wake-ups registered for the next two boundaries. Ones iOS
  /// still lists are left alone. A tick that's stopped early ends early; the
  /// monitor extension ignores that (see `tickTarget`). App only.
  static func planTicks(at now: Date = Date()) {
    let center = DeviceActivityCenter()
    var targets = nextBoundaries(after: now, count: 2)
    // The detox's apps open again at midnight.
    if loadChallenges().contains(where: { $0.id == detoxId }),
       let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)),
       !targets.contains(midnight) {
      targets = (targets + [midnight]).sorted()
    }
    let want = Set(targets.map { DeviceActivityName(tickPrefix + String(Int($0.timeIntervalSince1970))) })
    let listed = Set(center.activities.filter { $0.rawValue.hasPrefix(tickPrefix) })
    let stale = listed.subtracting(want)
    stopMonitors(Array(stale))
    let cal = Calendar.current
    let parts: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
    for name in want.subtracting(listed) {
      guard let until = tickTarget(name.rawValue) else { continue }
      // Apple wants intervals of at least 15 minutes, so short ones start in the past.
      let start = min(now, until.addingTimeInterval(-15 * 60 - 5))
      let schedule = DeviceActivitySchedule(
        intervalStart: cal.dateComponents(parts, from: start),
        intervalEnd: cal.dateComponents(parts, from: until),
        repeats: false)
      do {
        try center.startMonitoring(name, during: schedule)
        log("tick set for \(until)")
      } catch {
        log("tick failed for \(until): \(error)")
      }
    }
  }

  // MARK: - Backup reminders

  // If iOS misses a wake-up, a scheduled shield only starts once Oruv
  // opens. So a reminder waits a minute after each start, and the monitor
  // extension takes it back when the shield starts on its own.

  static let backupPrefix = "oruv.backup."
  private static func backupId(_ start: Date) -> String { backupPrefix + String(Int(start.timeIntervalSince1970)) }

  /// Whether a shield has anything to block.
  private static func blocksSomething(_ id: String) -> Bool {
    let sel = loadSelection(id)
    return !(sel.applicationTokens.isEmpty && sel.categoryTokens.isEmpty && sel.webDomainTokens.isEmpty)
  }

  /// Schedules reminders for the next few starts, and drops the rest.
  static func planBackups(at now: Date = Date()) {
    let cal = Calendar.current
    let today = cal.startOfDay(for: now)
    var starts: [Date: String] = [:]
    for sh in loadShields() where sh.enabled && sh.isScheduled && windowLength(sh) > 1 && blocksSomething(sh.id) {
      for offset in 0...7 {
        guard let day = cal.date(byAdding: .day, value: offset, to: today),
              sh.days.contains(isoWeekday(day, calendar: cal)),
              let start = cal.date(bySettingHour: sh.startMinute! / 60, minute: sh.startMinute! % 60, second: 0, of: day),
              start > now else { continue }
        starts[start] = starts[start] ?? sh.name
      }
    }
    let next = starts.sorted { $0.key < $1.key }.prefix(8)
    let wanted = Set(next.map { backupId($0.key) })
    let center = UNUserNotificationCenter.current()
    center.getPendingNotificationRequests { pending in
      let old = pending.map(\.identifier).filter { $0.hasPrefix(backupPrefix) && !wanted.contains($0) }
      if !old.isEmpty { center.removePendingNotificationRequests(withIdentifiers: old) }
      for (start, name) in next {
        notify(id: backupId(start), title: "Time for \(name)",
               body: "Your apps may not be blocked yet. Tap to start.", at: start.addingTimeInterval(60))
      }
    }
  }

  /// The shields running now started, so their reminders aren't needed.
  static func cancelBackups(at now: Date = Date()) {
    let ids = loadShields().compactMap { windowStart($0, at: now) }.map(backupId)
    guard !ids.isEmpty else { return }
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: ids)
    center.removeDeliveredNotifications(withIdentifiers: ids)
  }

  /// Minutes since midnight each daily monitor runs from and to. iOS wants
  /// at least 15 minutes, so a short window gets one for its start and one
  /// for its end.
  static func dailySpans() -> Set<[Int]> {
    var out = Set<[Int]>()
    for sh in loadShields() where sh.enabled && sh.isScheduled {
      guard let s = sh.startMinute, let e = sh.endMinute, windowLength(sh) > 0 else { continue }
      if windowLength(sh) >= 15 {
        out.insert([s, e])
      } else {
        out.insert([s, (s + 20) % 1440])
        out.insert([e, (e + 20) % 1440])
      }
    }
    return out
  }

  /// Sets the wake-ups from the shields as they are now. Ones already set
  /// are left alone. App only.
  static func syncScheduleMonitors() {
    let center = DeviceActivityCenter()
    let want = Dictionary(uniqueKeysWithValues: dailySpans().map {
      (DeviceActivityName(schedulePrefix + "\($0[0])-\($0[1])"), $0)
    })
    let old = center.activities.filter {
      ($0.rawValue.hasPrefix(schedulePrefix) && want[$0] == nil) || !$0.rawValue.hasPrefix("oruv.v2.")
    }
    stopMonitors(old)
    let listed = Set(center.activities)
    for (name, span) in want where !listed.contains(name) {
      do {
        try center.startMonitoring(name, during: DeviceActivitySchedule(
          intervalStart: DateComponents(hour: span[0] / 60, minute: span[0] % 60),
          intervalEnd: DateComponents(hour: span[1] / 60, minute: span[1] % 60),
          repeats: true))
        log("daily set \(name.rawValue)")
      } catch {
        log("daily failed \(name.rawValue): \(error)")
      }
    }
    planTicks()
    planBackups()
    cancelBackups()
  }

  /// Records scheduled windows opening and closing as sched_start and
  /// sched_end events, which the app turns into protected time. Only shields
  /// that block something count. Safe to call any time: it compares with
  /// what it saw last.
  static func noteWindows(at now: Date = Date()) {
    guard let d = defaults else { return }
    let key = "oruv.v2.windows"
    var open = (d.dictionary(forKey: key) as? [String: Double]) ?? [:]
    let shields = loadShields()
    var current: [String: Date] = [:]
    for sh in shields {
      guard let start = windowStart(sh, at: now) else { continue }
      let sel = loadSelection(sh.id)
      if sel.applicationTokens.isEmpty && sel.categoryTokens.isEmpty && sel.webDomainTokens.isEmpty { continue }
      current[sh.id] = start
    }
    for (id, ms) in open {
      let start = Date(timeIntervalSince1970: ms)
      if let c = current[id], abs(c.timeIntervalSince(start)) < 1 { continue }
      // Closed at its scheduled end if that has passed, else now (switched off).
      var end = now
      if let sh = shields.first(where: { $0.id == id }) {
        let planned = start.addingTimeInterval(Double(windowLength(sh)) * 60)
        if planned <= now { end = planned }
      }
      appendEvent(.init(id: newId(), type: "sched_end", at: end, shieldId: id))
      open[id] = nil
    }
    for (id, start) in current where open[id] == nil {
      appendEvent(.init(id: newId(), type: "sched_start", at: start, shieldId: id))
      open[id] = start.timeIntervalSince1970
    }
    d.set(open, forKey: key)
  }

  // MARK: - Doomscroll alerts

  // iOS only reports how many minutes the picked apps were used since the
  // monitor's interval started, not sessions. So the monitor fires an event
  // after every 5 minutes of use, and the extension treats events arriving
  // about 5 minutes apart as one unbroken stretch. A longer gap means the
  // user stopped, and the stretch starts over.

  static let nudgeActivity = DeviceActivityName("oruv.v2.nudge")
  /// Selection of the apps and categories (social, games) to watch.
  static let nudgeSelection = "nudge"
  /// For testing only: alerts at 5, 7, 9, 11, then every 2 minutes, with
  /// an event every minute. Keep false in builds that ship.
  static let nudgeTestLevels = false
  static let nudgeStep = nudgeTestLevels ? 1 : 5
  /// Events stop after this much use in a day.
  static let nudgeMaxMinutes = nudgeTestLevels ? 60 : 120
  /// Bump when the events change, so phones re-register the monitor.
  static let nudgeVersion = 4
  /// Extra wall-clock time allowed between two events before the stretch
  /// counts as broken (switching apps briefly, a quick reply).
  static let nudgeGrace: TimeInterval = 4 * 60
  private static let nudgeOnKey = "oruv.v2.nudge.on"
  private static let nudgeStateKey = "oruv.v2.nudge.state"

  static var nudgeOn: Bool {
    get { defaults?.bool(forKey: nudgeOnKey) ?? false }
    set { defaults?.set(newValue, forKey: nudgeOnKey) }
  }

  static func nudgeEventName(_ minutes: Int) -> DeviceActivityEvent.Name {
    DeviceActivityEvent.Name("u\(minutes)")
  }

  static func nudgeMinutes(_ event: DeviceActivityEvent.Name) -> Int? {
    let r = event.rawValue
    guard r.hasPrefix("u") else { return nil }
    return Int(r.dropFirst())
  }

  /// Registers the daily monitor (or stops it). Re-registering restarts the
  /// day's count from zero, so only call it when the toggle or picks change;
  /// otherwise use `ensureNudgeMonitor`. Returns whether it's running.
  @discardableResult
  static func syncNudgeMonitor() -> Bool {
    let center = DeviceActivityCenter()
    center.stopMonitoring([nudgeActivity])
    defaults?.removeObject(forKey: nudgeStateKey)
    let sel = loadSelection(nudgeSelection)
    guard nudgeOn,
          !(sel.applicationTokens.isEmpty && sel.categoryTokens.isEmpty && sel.webDomainTokens.isEmpty)
    else {
      forgetRegistration(nudgeActivity)
      return false
    }
    var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
    for m in stride(from: nudgeStep, through: nudgeMaxMinutes, by: nudgeStep) {
      events[nudgeEventName(m)] = DeviceActivityEvent(
        applications: sel.applicationTokens,
        categories: sel.categoryTokens,
        webDomains: sel.webDomainTokens,
        threshold: DateComponents(hour: m / 60, minute: m % 60))
    }
    let schedule = DeviceActivitySchedule(
      intervalStart: DateComponents(hour: 0, minute: 0),
      intervalEnd: DateComponents(hour: 23, minute: 59),
      repeats: true)
    noteRegistration(nudgeActivity, sig: nudgeSig())
    do {
      try center.startMonitoring(nudgeActivity, during: schedule, events: events)
      log("nudge monitor set (\(events.count) events; \(sel.applicationTokens.count) apps, \(sel.categoryTokens.count) categories, \(sel.webDomainTokens.count) sites)")
      return true
    } catch {
      forgetRegistration(nudgeActivity)
      log("nudge monitor failed: \(error)")
      return false
    }
  }

  private static func nudgeSig() -> String {
    monitorSig(read(selectionFile(nudgeSelection)) ?? Data(), "nudge|\(nudgeVersion)")
  }

  /// Registers the monitor if it should run but isn't known to be counting
  /// today. Returns whether it's running.
  @discardableResult
  static func ensureNudgeMonitor() -> Bool {
    guard nudgeOn else { return false }
    let start = Calendar.current.startOfDay(for: Date())
    if DeviceActivityCenter().activities.contains(nudgeActivity),
       loadUsage(nudgeActivity).counting(sig: nudgeSig(), day: dayKey(Date()), windowStart: start, now: Date()) {
      return true
    }
    return syncNudgeMonitor()
  }

  /// The minute marks that get a notification: 30, then every 15
  /// (test build: 5, 7, 9, 11, then every 2).
  static func nextNudgeLevel(after level: Int) -> Int {
    if nudgeTestLevels { return level < 5 ? 5 : level + 2 }
    return level < 30 ? 30 : level + 15
  }

  private struct NudgeState: Codable {
    var day: String
    var lastMinutes: Int
    var lastAt: Date
    var streakStart: Date
    var streakMinutes: Int
    var alerted: Int
    var lastNoteId: String?
  }

  /// The monitor saw `minutes` of use today. Extends or restarts the
  /// stretch and notifies when it crosses the next mark. Uses UserDefaults
  /// only, so it stays quick inside the extension.
  static func nudgeReached(minutes: Int, at now: Date = Date()) {
    guard let d = defaults else { return }
    let day = dayKey(now)
    var st = d.data(forKey: nudgeStateKey).flatMap { try? JSONDecoder().decode(NudgeState.self, from: $0) }
    if st?.day != day { st = nil }
    // iOS sometimes delivers an event twice.
    if let s = st, minutes <= s.lastMinutes { return }
    // And sometimes before the time was really used.
    var usage = loadUsage(nudgeActivity)
    guard usage.record(mark: minutes, day: day, windowStart: Calendar.current.startOfDay(for: now), now: now) != nil else {
      saveUsage(nudgeActivity, usage)
      log("nudge \(minutes) min ignored")
      return
    }
    saveUsage(nudgeActivity, usage)

    let step = TimeInterval(nudgeStep * 60)
    var s: NudgeState
    if var prev = st {
      let used = minutes - prev.lastMinutes
      if now.timeIntervalSince(prev.lastAt) <= TimeInterval(used * 60) + nudgeGrace {
        prev.streakMinutes += used
      } else {
        prev.streakMinutes = nudgeStep
        prev.streakStart = now.addingTimeInterval(-step)
        prev.alerted = 0
      }
      prev.lastMinutes = minutes
      prev.lastAt = now
      s = prev
    } else {
      s = NudgeState(day: day, lastMinutes: minutes, lastAt: now,
                     streakStart: now.addingTimeInterval(-step), streakMinutes: nudgeStep, alerted: 0)
    }

    var level = s.alerted
    while nextNudgeLevel(after: level) <= s.streakMinutes { level = nextNudgeLevel(after: level) }
    if level > s.alerted {
      s.alerted = level
      let id = "oruv.nudge.\(day).\(s.streakMinutes)"
      // Keep one alert on the lock screen: the newest.
      if let old = s.lastNoteId {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [old])
      }
      s.lastNoteId = id
      let (title, body) = nudgeText(minutes: s.streakMinutes, since: s.streakStart)
      notify(id: id, title: title, body: body)
      log("nudge \(s.streakMinutes) min in a row")
    }
    if let data = try? JSONEncoder().encode(s) { d.set(data, forKey: nudgeStateKey) }
  }

  static func nudgeText(minutes: Int, since: Date) -> (String, String) {
    let f = DateFormatter()
    f.timeStyle = .short
    f.dateStyle = .none
    let t = f.string(from: since)
    let span = minutes >= 60 && minutes % 60 == 0
      ? "\(minutes / 60) hour\(minutes == 60 ? "" : "s")"
      : "\(minutes) minutes"
    let title = "You’ve been scrolling for \(span)"
    let body: String
    switch minutes {
    case ..<45: body = "Nonstop since \(t). Is this still what you want to be doing?"
    case ..<60: body = "Since \(t), without a break. A short walk beats the next post."
    case ..<75: body = "Still going since \(t). Put the phone down for a few minutes."
    default: body = "You’ve been at it since \(t). Oru’s asking you to stop here."
    }
    return (title, body)
  }

  // MARK: - Log

  /// The last 200 lines from the app and extensions, for debugging
  /// blocking that happens while the app is closed.
  static func log(_ line: String) {
    guard let d = defaults else { return }
    let f = DateFormatter()
    f.dateFormat = "MM-dd HH:mm:ss"
    var lines = d.stringArray(forKey: "oruv.v2.log") ?? []
    lines.append(f.string(from: Date()) + " " + line)
    if lines.count > 200 { lines.removeFirst(lines.count - 200) }
    d.set(lines, forKey: "oruv.v2.log")
  }

  /// Stops monitors left behind by the pre-redesign app and clears its store.
  static func retireLegacy() {
    let center = DeviceActivityCenter()
    let legacy = center.activities.filter { !$0.rawValue.hasPrefix("oruv.v2.") }
    stopMonitors(legacy)
    ManagedSettingsStore().clearAllSettings()
  }

  static func newId() -> String { UUID().uuidString.lowercased() }
}
