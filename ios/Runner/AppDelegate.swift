import Flutter
import UIKit
import SwiftUI
import Combine
import UserNotifications
#if canImport(FamilyControls)
import FamilyControls
import ManagedSettings
#endif
#if canImport(DeviceActivity)
import DeviceActivity
#endif

#if canImport(FamilyControls)
public struct StoredSchedule: Codable {
  public let id: String
  public let title: String
  public let startHour: Int
  public let startMinute: Int
  public let endHour: Int
  public let endMinute: Int
  public let activeDays: [String]
  public let isActive: Bool

  public init(
    id: String,
    title: String,
    startHour: Int,
    startMinute: Int,
    endHour: Int,
    endMinute: Int,
    activeDays: [String],
    isActive: Bool
  ) {
    self.id = id
    self.title = title
    self.startHour = startHour
    self.startMinute = startMinute
    self.endHour = endHour
    self.endMinute = endMinute
    self.activeDays = activeDays
    self.isActive = isActive
  }

  public func isScheduled(forWeekday weekday: Int) -> Bool {
    if activeDays.isEmpty { return true }
    let key: String
    switch weekday {
    case 1: key = "S2" // Sunday
    case 2: key = "M"  // Monday
    case 3: key = "T"  // Tuesday
    case 4: key = "W"  // Wednesday
    case 5: key = "T2" // Thursday
    case 6: key = "F"  // Friday
    case 7: key = "S"  // Saturday
    default: key = "M"
    }
    return activeDays.contains(key)
  }

  public func isCurrentlyRunning(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
    guard isActive else { return false }

    let weekday = calendar.component(.weekday, from: date)
    let hour = calendar.component(.hour, from: date)
    let minute = calendar.component(.minute, from: date)
    let nowMins = hour * 60 + minute

    let startMins = startHour * 60 + startMinute
    let endMins = endHour * 60 + endMinute

    if startMins <= endMins {
      guard isScheduled(forWeekday: weekday) else { return false }
      return nowMins >= startMins && nowMins < endMins
    } else {
      // Overnight schedule (e.g. 10:00 PM to 7:00 AM)
      if nowMins >= startMins {
        return isScheduled(forWeekday: weekday)
      }
      if nowMins < endMins {
        let yesterdayWeekday = weekday == 1 ? 7 : weekday - 1
        return isScheduled(forWeekday: yesterdayWeekday) || isScheduled(forWeekday: weekday)
      }
      return false
    }
  }
}

@available(iOS 16.0, *)
class ScreenTimeManager: ObservableObject {
  static let shared = ScreenTimeManager()
  static let appGroupId = "group.app.iftekarhossain.oruv"
  private let storageKey = "oruv_family_activity_selection"
  private static let selectionFileName = "family_activity_selection.plist"
  private static let schedulesFileName = "stored_schedules.json"
  private static let mindfulBreakFileName = "mindful_break_state.json"
  private static let syncedSignatureKey = "oruv_last_synced_schedules_signature"
  private let store = ManagedSettingsStore()

  var methodChannel: FlutterMethodChannel?
  var isShieldActive: Bool = false
  private var hasAppliedInitialShieldState: Bool = false
  private var isResettingState: Bool = false
  var resolvedTokenNamesCache: [String: String] = [:]
  private(set) var storedSchedules: [StoredSchedule] = []
  private var lastSyncedSchedulesSignature: String? = nil

  private var breakTimer: Timer?
  private var breakBgTaskId: UIBackgroundTaskIdentifier = .invalid
  private(set) var mindfulBreakEndTime: Date? = nil

  @Published private(set) var orderedAppTokens: [ApplicationToken] = []
  @Published private(set) var orderedCategoryTokens: [ActivityCategoryToken] = []
  @Published var mostBlockedAppToken: ApplicationToken? = nil
  @Published var mostBlockedCategoryToken: ActivityCategoryToken? = nil

  @Published var activitySelection = FamilyActivitySelection() {
    didSet {
      refreshOrderedTokens()
      if isResettingState {
        notifyFlutter()
        return
      }
      saveSelection()
      notifyFlutter()
      if isShieldActive {
        applyShield(force: true)
      }
      startDailyDeviceActivityMonitoring()
      syncScheduleMonitors()
    }
  }

  private init() {
    let sharedDefaults = UserDefaults(suiteName: Self.appGroupId)
    self.lastSyncedSchedulesSignature = sharedDefaults?.string(forKey: Self.syncedSignatureKey)

    if let fileData = Self.readAppGroupData(named: Self.selectionFileName),
       let decoded = try? PropertyListDecoder().decode(FamilyActivitySelection.self, from: fileData) {
      self.activitySelection = decoded
      refreshOrderedTokens()
      saveSelection()
    } else if let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? PropertyListDecoder().decode(FamilyActivitySelection.self, from: data) {
      self.activitySelection = decoded
      refreshOrderedTokens()
      saveSelection()
    } else if let groupData = sharedDefaults?.data(forKey: storageKey),
              let decoded = try? PropertyListDecoder().decode(FamilyActivitySelection.self, from: groupData) {
      self.activitySelection = decoded
      refreshOrderedTokens()
      saveSelection()
    }

    if let fileData = Self.readAppGroupData(named: Self.schedulesFileName),
       let decoded = try? JSONDecoder().decode([StoredSchedule].self, from: fileData) {
      self.storedSchedules = decoded
      syncScheduleMonitors(with: decoded)
    } else if let schedulesData = sharedDefaults?.data(forKey: "oruv_stored_schedules"),
              let decoded = try? JSONDecoder().decode([StoredSchedule].self, from: schedulesData) {
      self.storedSchedules = decoded
      persistSchedulesToAppGroup(decoded)
      syncScheduleMonitors(with: decoded)
    }
  }

  private static func readAppGroupData(named fileName: String) -> Data? {
    guard let containerURL = FileManager.default.containerURL(
      forSecurityApplicationGroupIdentifier: appGroupId
    ) else {
      return nil
    }
    let fileURL = containerURL.appendingPathComponent(fileName)
    var resultData: Data? = nil
    let coordinator = NSFileCoordinator(filePresenter: nil)
    coordinator.coordinate(readingItemAt: fileURL, options: .withoutChanges, error: nil) { targetURL in
      resultData = try? Data(contentsOf: targetURL)
    }
    return resultData
  }

  private static func removeAppGroupFile(named fileName: String) {
    guard let containerURL = FileManager.default.containerURL(
      forSecurityApplicationGroupIdentifier: appGroupId
    ) else {
      return
    }
    let fileURL = containerURL.appendingPathComponent(fileName)
    let coordinator = NSFileCoordinator(filePresenter: nil)
    coordinator.coordinate(writingItemAt: fileURL, options: .forDeleting, error: nil) { targetURL in
      try? FileManager.default.removeItem(at: targetURL)
    }
  }

  private func persistSchedulesToAppGroup(_ schedules: [StoredSchedule]) {
    if let encoded = try? JSONEncoder().encode(schedules) {
      let sharedDefaults = UserDefaults(suiteName: Self.appGroupId)
      sharedDefaults?.set(encoded, forKey: "oruv_stored_schedules")
      sharedDefaults?.synchronize()
      if let containerURL = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: Self.appGroupId
      ) {
        let fileURL = containerURL.appendingPathComponent(Self.schedulesFileName)
        Self.writeProtectedAppGroupData(encoded, to: fileURL)
      }
    }
  }

  private func refreshOrderedTokens() {
    orderedAppTokens = Array(activitySelection.applicationTokens)
    orderedCategoryTokens = Array(activitySelection.categoryTokens)
  }

  func saveSelection() {
    if let encoded = try? PropertyListEncoder().encode(activitySelection) {
      UserDefaults.standard.set(encoded, forKey: storageKey)
      let sharedDefaults = UserDefaults(suiteName: Self.appGroupId)
      sharedDefaults?.set(encoded, forKey: storageKey)
      sharedDefaults?.synchronize()
      if let containerURL = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: Self.appGroupId
      ) {
        let fileURL = containerURL.appendingPathComponent(Self.selectionFileName)
        Self.writeProtectedAppGroupData(encoded, to: fileURL)
      }
    }
  }

  func notifyFlutter() {
    let appsCount = orderedAppTokens.count
    let categoriesCount = orderedCategoryTokens.count
    let domainsCount = activitySelection.webDomainTokens.count
    let totalCount = appsCount + categoriesCount + domainsCount

    DispatchQueue.main.async { [weak self] in
      self?.methodChannel?.invokeMethod("onSelectionChanged", arguments: [
        "appsCount": appsCount,
        "categoriesCount": categoriesCount,
        "domainsCount": domainsCount,
        "totalCount": totalCount
      ])
    }
  }

  private var isMonitoringStarted: Bool = false

  private var storeHasActiveShield: Bool {
    return store.shield.applications != nil ||
           store.shield.applicationCategories != nil ||
           store.shield.webDomains != nil
  }

  func applyShield(force: Bool = false) {
    let sharedDefaults = UserDefaults(suiteName: Self.appGroupId)
    let groupActive = sharedDefaults?.bool(forKey: "oruv_is_shield_active") ?? isShieldActive
    guard force || !isShieldActive || !groupActive || !storeHasActiveShield || !hasAppliedInitialShieldState else { return }
    isShieldActive = true
    hasAppliedInitialShieldState = true
    sharedDefaults?.set(true, forKey: "oruv_is_shield_active")
    store.shield.applications = activitySelection.applicationTokens.isEmpty
      ? nil
      : activitySelection.applicationTokens
    store.shield.applicationCategories = activitySelection.categoryTokens.isEmpty
      ? nil
      : .specific(activitySelection.categoryTokens)
    store.shield.webDomains = activitySelection.webDomainTokens.isEmpty
      ? nil
      : activitySelection.webDomainTokens
  }

  func clearShield(force: Bool = false) {
    let sharedDefaults = UserDefaults(suiteName: Self.appGroupId)
    let groupActive = sharedDefaults?.bool(forKey: "oruv_is_shield_active") ?? isShieldActive
    guard force || isShieldActive || groupActive || storeHasActiveShield || !hasAppliedInitialShieldState else { return }
    isShieldActive = false
    hasAppliedInitialShieldState = true
    sharedDefaults?.set(false, forKey: "oruv_is_shield_active")
    store.shield.applications = nil
    store.shield.applicationCategories = nil
    store.shield.webDomains = nil
  }

  func syncShield(shouldBlock: Bool, breakEndTime: Date? = nil) {
    if shouldBlock {
      cancelMindfulBreak()
      applyShield()
    } else {
      if let breakEndTime = breakEndTime {
        if Date() >= breakEndTime {
          cancelMindfulBreak()
          applyShield(force: true)
          return
        }
        clearShield()
        scheduleMindfulBreak(until: breakEndTime)
      } else {
        cancelMindfulBreak()
        clearShield()
      }
    }
  }

  private func persistMindfulBreakEndTime(_ targetDate: Date?) {
    let sharedDefaults = UserDefaults(suiteName: Self.appGroupId)
    if let targetDate = targetDate {
      let ts = targetDate.timeIntervalSince1970
      sharedDefaults?.set(ts, forKey: "oruv_mindful_break_end_time")
      sharedDefaults?.synchronize()
      if let containerURL = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: Self.appGroupId
      ),
         let data = try? JSONSerialization.data(withJSONObject: ["breakEndTime": ts], options: []) {
        let fileURL = containerURL.appendingPathComponent(Self.mindfulBreakFileName)
        Self.writeProtectedAppGroupData(data, to: fileURL)
      }
    } else {
      sharedDefaults?.removeObject(forKey: "oruv_mindful_break_end_time")
      sharedDefaults?.synchronize()
      Self.removeAppGroupFile(named: Self.mindfulBreakFileName)
    }
  }

  private func readPersistedMindfulBreakEndTime() -> Date? {
    if let data = Self.readAppGroupData(named: Self.mindfulBreakFileName),
       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let ts = (json["breakEndTime"] as? NSNumber)?.doubleValue ?? (json["breakEndTime"] as? Double),
       ts > 0 {
      return Date(timeIntervalSince1970: ts)
    }
    let ts = UserDefaults(suiteName: Self.appGroupId)?.double(forKey: "oruv_mindful_break_end_time") ?? 0
    if ts > 0 {
      return Date(timeIntervalSince1970: ts)
    }
    return nil
  }

  func scheduleMindfulBreak(until targetDate: Date) {
    cancelMindfulBreakTimerOnly()
    mindfulBreakEndTime = targetDate
    persistMindfulBreakEndTime(targetDate)

    if Date() >= targetDate {
      applyShield(force: true)
      mindfulBreakEndTime = nil
      persistMindfulBreakEndTime(nil)
      stopMindfulBreakDeviceActivityMonitor()
      return
    }

    registerMindfulBreakDeviceActivityMonitor(at: targetDate)

    let interval = max(1.0, targetDate.timeIntervalSinceNow)
    breakTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
      self?.applyShield(force: true)
      self?.cancelMindfulBreak()
    }

    if breakBgTaskId == .invalid {
      breakBgTaskId = UIApplication.shared.beginBackgroundTask(withName: "MindfulBreakReShield") { [weak self] in
        guard let self = self else { return }
        if let end = self.mindfulBreakEndTime, Date() >= end {
          self.applyShield(force: true)
        }
        if self.breakBgTaskId != .invalid {
          UIApplication.shared.endBackgroundTask(self.breakBgTaskId)
          self.breakBgTaskId = .invalid
        }
      }
    }

    scheduleBreakEndNotification(at: targetDate)
  }

  private func registerMindfulBreakDeviceActivityMonitor(at targetDate: Date) {
    #if canImport(DeviceActivity)
    guard AuthorizationCenter.shared.authorizationStatus == .approved else { return }
    let center = DeviceActivityCenter()
    let activityName = DeviceActivityName("oruv.mindful_break.end")

    let calendar = Calendar.current
    let startHour = calendar.component(.hour, from: targetDate)
    let startMinute = calendar.component(.minute, from: targetDate)
    let startTotalMins = startHour * 60 + startMinute
    let paddedEndMins = (startTotalMins + 15) % 1440

    let schedule = DeviceActivitySchedule(
      intervalStart: DateComponents(hour: startHour, minute: startMinute),
      intervalEnd: DateComponents(hour: paddedEndMins / 60, minute: paddedEndMins % 60),
      repeats: false
    )
    do {
      try center.startMonitoring(activityName, during: schedule)
    } catch {
      NSLog("[ScreenTimeManager] Failed to register mindful break end monitor: %@", error.localizedDescription)
    }
    #endif
  }

  private func stopMindfulBreakDeviceActivityMonitor() {
    #if canImport(DeviceActivity)
    let center = DeviceActivityCenter()
    let activityName = DeviceActivityName("oruv.mindful_break.end")
    if center.activities.contains(activityName) {
      center.stopMonitoring([activityName])
    }
    #endif
  }

  func cancelMindfulBreak() {
    cancelMindfulBreakTimerOnly()
    mindfulBreakEndTime = nil
    persistMindfulBreakEndTime(nil)
    stopMindfulBreakDeviceActivityMonitor()
    UNUserNotificationCenter.current().removePendingNotificationRequests(
      withIdentifiers: ["oruv.mindful_break_ended"]
    )
  }

  private func cancelMindfulBreakTimerOnly() {
    breakTimer?.invalidate()
    breakTimer = nil
    if breakBgTaskId != .invalid {
      UIApplication.shared.endBackgroundTask(breakBgTaskId)
      breakBgTaskId = .invalid
    }
  }

  func checkMindfulBreakExpiry() {
    if let targetDate = readPersistedMindfulBreakEndTime() {
      if Date() >= targetDate {
        persistMindfulBreakEndTime(nil)
        applyShield(force: true)
        cancelMindfulBreak()
      } else {
        mindfulBreakEndTime = targetDate
      }
    }
  }

  private func scheduleBreakEndNotification(at date: Date) {
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { settings in
      guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
      let content = UNMutableNotificationContent()
      content.title = "Mindful Break Ended"
      content.body = "Your focus shields have automatically resumed and blocked apps are locked."
      content.sound = .default

      let triggerDate = Calendar.current.dateComponents(
        [.year, .month, .day, .hour, .minute, .second],
        from: date
      )
      let trigger = UNCalendarNotificationTrigger(dateMatching: triggerDate, repeats: false)
      let request = UNNotificationRequest(
        identifier: "oruv.mindful_break_ended",
        content: content,
        trigger: trigger
      )
      center.removePendingNotificationRequests(withIdentifiers: ["oruv.mindful_break_ended"])
      center.add(request)
    }
  }

  func startDailyDeviceActivityMonitoring() {
    #if canImport(DeviceActivity)
    guard !isMonitoringStarted else { return }
    guard AuthorizationCenter.shared.authorizationStatus == .approved else { return }
    let center = DeviceActivityCenter()
    let activityName = DeviceActivityName("oruv.daily.activity")
    if center.activities.contains(activityName) {
      isMonitoringStarted = true
      return
    }
    let schedule = DeviceActivitySchedule(
      intervalStart: DateComponents(hour: 0, minute: 0),
      intervalEnd: DateComponents(hour: 23, minute: 59),
      repeats: true
    )
    do {
      try center.startMonitoring(activityName, during: schedule)
      isMonitoringStarted = true
    } catch {
      // Monitoring already active or requires physical device
    }
    #endif
  }

  func updateSchedules(from rawList: [[String: Any]]?) {
    guard let rawList = rawList else { return }
    var parsed: [StoredSchedule] = []
    for dict in rawList {
      let id = (dict["id"] as? String) ?? ""
      guard !id.isEmpty else { continue }
      let title = (dict["title"] as? String) ?? "Focus"
      let startHour = (dict["startHour"] as? NSNumber)?.intValue ?? (dict["startHour"] as? Int) ?? 0
      let startMinute = (dict["startMinute"] as? NSNumber)?.intValue ?? (dict["startMinute"] as? Int) ?? 0
      let endHour = (dict["endHour"] as? NSNumber)?.intValue ?? (dict["endHour"] as? Int) ?? 0
      let endMinute = (dict["endMinute"] as? NSNumber)?.intValue ?? (dict["endMinute"] as? Int) ?? 0
      let activeDays = (dict["activeDays"] as? [String]) ?? []
      let isActive = (dict["isActive"] as? Bool) ?? true

      parsed.append(StoredSchedule(
        id: id,
        title: title,
        startHour: startHour,
        startMinute: startMinute,
        endHour: endHour,
        endMinute: endMinute,
        activeDays: activeDays,
        isActive: isActive
      ))
    }
    self.storedSchedules = parsed
    persistSchedulesToAppGroup(parsed)
    syncScheduleMonitors(with: parsed)
  }

  func syncScheduleMonitors(with schedules: [StoredSchedule]? = nil, force: Bool = false) {
    #if canImport(DeviceActivity)
    guard AuthorizationCenter.shared.authorizationStatus == .approved else { return }
    let list = schedules ?? storedSchedules
    let center = DeviceActivityCenter()

    let activeSchedules = list.filter {
      $0.isActive && ($0.startHour != $0.endHour || $0.startMinute != $0.endMinute)
    }

    // Build all required DeviceActivityMonitor entries.
    // Encode the schedule's start/end time window into the DeviceActivityName ("..<startH>_<startM>_<endH>_<endM>")
    // so that when a user edits a schedule's time, the old monitor name and new monitor name are distinct
    // and never collide during stopMonitoring + startMonitoring in deviceactivityd.
    var desiredMonitors: [(name: DeviceActivityName, schedule: DeviceActivitySchedule, label: String)] = []
    for s in activeSchedules {
      let startTotalMins = s.startHour * 60 + s.startMinute
      let endTotalMins = s.endHour * 60 + s.endMinute
      let durationMins = endTotalMins > startTotalMins
        ? (endTotalMins - startTotalMins)
        : (1440 - startTotalMins + endTotalMins)
      let timeSuffix = "\(s.startHour)_\(s.startMinute)_\(s.endHour)_\(s.endMinute)"

      if durationMins >= 15 {
        let activityName = DeviceActivityName("oruv.schedule.\(s.id)..\(timeSuffix)")
        let schedule = DeviceActivitySchedule(
          intervalStart: DateComponents(hour: s.startHour, minute: s.startMinute),
          intervalEnd: DateComponents(hour: s.endHour, minute: s.endMinute),
          repeats: true
        )
        desiredMonitors.append((name: activityName, schedule: schedule, label: "\(s.id) (\(s.startHour):\(s.startMinute)-\(s.endHour):\(s.endMinute))"))
      } else {
        // 1. Start trigger monitor (padded to 15 mins so iOS accepts it and fires intervalDidStart at start time)
        let paddedStartEndMins = (startTotalMins + 15) % 1440
        let startActivityName = DeviceActivityName("oruv.schedule.\(s.id)..\(timeSuffix)")
        let startSchedule = DeviceActivitySchedule(
          intervalStart: DateComponents(hour: s.startHour, minute: s.startMinute),
          intervalEnd: DateComponents(hour: paddedStartEndMins / 60, minute: paddedStartEndMins % 60),
          repeats: true
        )
        desiredMonitors.append((name: startActivityName, schedule: startSchedule, label: "\(s.id) [short-start]"))

        // 2. End trigger monitor (starts at actual end time, padded to 15 mins so iOS fires intervalDidStart at end time)
        let paddedEndEndMins = (endTotalMins + 15) % 1440
        let endActivityName = DeviceActivityName("oruv.schedule.end.\(s.id)..\(timeSuffix)")
        let endSchedule = DeviceActivitySchedule(
          intervalStart: DateComponents(hour: s.endHour, minute: s.endMinute),
          intervalEnd: DateComponents(hour: paddedEndEndMins / 60, minute: paddedEndEndMins % 60),
          repeats: true
        )
        desiredMonitors.append((name: endActivityName, schedule: endSchedule, label: "\(s.id) [short-end]"))
      }
    }

    let desiredActivityNames = Set(desiredMonitors.map { $0.name })
    let newSignature = activeSchedules
      .sorted { $0.id < $1.id }
      .map { "\($0.id):\($0.isActive):\($0.startHour):\($0.startMinute):\($0.endHour):\($0.endMinute):\($0.activeDays.sorted().joined(separator: ","))" }
      .joined(separator: "|")

    let currentlyMonitored = Set(center.activities.filter { $0.rawValue.hasPrefix("oruv.schedule.") })
    if !force && currentlyMonitored == desiredActivityNames {
      if lastSyncedSchedulesSignature != newSignature {
        lastSyncedSchedulesSignature = newSignature
        UserDefaults(suiteName: Self.appGroupId)?.set(newSignature, forKey: Self.syncedSignatureKey)
      }
      return
    }

    // Diff-based update: only stop removed/outdated monitors and only start new/changed monitors
    let monitorsToStop = force ? currentlyMonitored : currentlyMonitored.subtracting(desiredActivityNames)
    if !monitorsToStop.isEmpty {
      center.stopMonitoring(Array(monitorsToStop))
    }

    let monitorsToStart = force
      ? desiredMonitors
      : desiredMonitors.filter { !currentlyMonitored.contains($0.name) }

    var allSucceeded = true
    for item in monitorsToStart {
      do {
        try center.startMonitoring(item.name, during: item.schedule)
        NSLog("[ScreenTimeManager] Registered monitor for %@", item.label)
      } catch {
        allSucceeded = false
        NSLog("[ScreenTimeManager] Failed to monitor schedule %@: %@", item.label, error.localizedDescription)
      }
    }

    if allSucceeded {
      lastSyncedSchedulesSignature = newSignature
      UserDefaults(suiteName: Self.appGroupId)?.set(newSignature, forKey: Self.syncedSignatureKey)
    }
    #endif
  }

  func evaluateCurrentShieldState() {
    checkMindfulBreakExpiry()
    let isBreakActive = mindfulBreakEndTime != nil && Date() < mindfulBreakEndTime!
    if isBreakActive {
      clearShield(force: true)
      return
    }
    if storedSchedules.isEmpty {
      if let fileData = Self.readAppGroupData(named: Self.schedulesFileName),
         let decoded = try? JSONDecoder().decode([StoredSchedule].self, from: fileData) {
        storedSchedules = decoded
      }
    }
    syncScheduleMonitors()
    let shouldBlock = storedSchedules.contains { $0.isCurrentlyRunning() }
    if shouldBlock {
      applyShield(force: true)
    } else {
      clearShield(force: true)
    }
  }

  static func writeProtectedAppGroupData(_ data: Data, to url: URL) {
    let coordinator = NSFileCoordinator(filePresenter: nil)
    coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: nil) { targetURL in
      try? data.write(to: targetURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      var mutableURL = targetURL
      var resourceValues = URLResourceValues()
      resourceValues.isExcludedFromBackup = true
      try? mutableURL.setResourceValues(resourceValues)
    }
  }

  static func clearAppGroupTelemetryAndCache(includeMetrics: Bool = true) {
    let sharedDefaults = UserDefaults(suiteName: appGroupId)
    let telemetryKeys = [
      "oruv_blocked_attempts_date",
      "oruv_blocked_attempts_today",
      "oruv_blocked_token_counts",
      "oruv_blocked_token_names",
      "oruv_most_blocked_token_key",
      "oruv_most_blocked_app_name",
      "oruv_most_blocked_app_count",
      "oruv_total_blocked_today",
      "oruv_last_open_timestamps",
      "oruv_last_shielded_app_name",
    ]
    let metricsKeys = [
      "oruv_daily_total_minutes",
      "oruv_yesterday_total_minutes",
      "oruv_time_saved_text",
      "oruv_time_saved_label",
      "oruv_is_saving_time",
      "oruv_diff_minutes",
      "oruv_daily_apps",
      "oruv_insights_time_saved_text",
      "oruv_insights_time_saved_label",
      "oruv_insights_is_saving_time",
      "oruv_insights_today_minutes",
      "oruv_insights_yesterday_minutes",
      "oruv_insights_diff_minutes",
      "oruv_session_remaining",
      "oruv_protected_today",
      "oruv_screen_time_today",
      "oruv_schedule_title",
      "oruv_projected_time",
      "oruv_projected_label",
    ]
    for key in telemetryKeys {
      sharedDefaults?.removeObject(forKey: key)
    }
    if includeMetrics {
      for key in metricsKeys {
        sharedDefaults?.removeObject(forKey: key)
      }
    }

    if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupId) {
      let filesToRemove = includeMetrics
        ? ["blocked_attempts.json", "app_names.json", "screen_time_stats.json", "insights_metrics.json"]
        : ["blocked_attempts.json", "app_names.json"]
      let coordinator = NSFileCoordinator(filePresenter: nil)
      for name in filesToRemove {
        let fileURL = containerURL.appendingPathComponent(name)
        coordinator.coordinate(writingItemAt: fileURL, options: .forDeleting, error: nil) { targetURL in
          try? FileManager.default.removeItem(at: targetURL)
        }
      }
    }
    sharedDefaults?.synchronize()
  }

  func resetLocalState(clearSelection: Bool) {
    cancelMindfulBreak()
    clearShield(force: true)
    hasAppliedInitialShieldState = false
    lastSyncedSchedulesSignature = nil
    UserDefaults(suiteName: Self.appGroupId)?.removeObject(forKey: Self.syncedSignatureKey)

    #if canImport(DeviceActivity)
    let center = DeviceActivityCenter()
    let scheduleActivities = center.activities.filter {
      $0.rawValue.hasPrefix("oruv.schedule.") || $0.rawValue == "oruv.mindful_break.end"
    }
    if !scheduleActivities.isEmpty {
      center.stopMonitoring(scheduleActivities)
    }
    if isMonitoringStarted {
      center.stopMonitoring([DeviceActivityName("oruv.daily.activity")])
      isMonitoringStarted = false
    }
    #endif

    resolvedTokenNamesCache.removeAll()
    mostBlockedAppToken = nil
    mostBlockedCategoryToken = nil

    if clearSelection {
      storedSchedules.removeAll()
      UserDefaults(suiteName: Self.appGroupId)?.removeObject(forKey: "oruv_stored_schedules")
      Self.removeAppGroupFile(named: Self.schedulesFileName)
      Self.removeAppGroupFile(named: Self.selectionFileName)
      Self.removeAppGroupFile(named: Self.mindfulBreakFileName)
      isResettingState = true
      activitySelection = FamilyActivitySelection()
      isResettingState = false
      UserDefaults.standard.removeObject(forKey: storageKey)
      UserDefaults(suiteName: Self.appGroupId)?.removeObject(forKey: storageKey)
    }

    Self.clearAppGroupTelemetryAndCache(includeMetrics: true)
  }
}

@available(iOS 16.0, *)
struct NativeFamilyActivityPickerView: View {
  @ObservedObject var manager = ScreenTimeManager.shared

  var body: some View {
    FamilyActivityPicker(selection: $manager.activitySelection)
      .preferredColorScheme(.dark)
      .background(Color(red: 0.11, green: 0.11, blue: 0.12))
  }
}

@available(iOS 16.0, *)
struct NativeSelectedAppsIconsView: View {
  @ObservedObject var manager = ScreenTimeManager.shared
  var alignLeft: Bool = false

  var body: some View {
    let appTokens = manager.orderedAppTokens
    let catTokens = manager.orderedCategoryTokens
    let domainTokens = Array(manager.activitySelection.webDomainTokens)
    let totalCount = appTokens.count + catTokens.count + domainTokens.count

    let maxIcons = 3
    let displayedApps = Array(appTokens.prefix(maxIcons))
    let remainingSlots = max(0, maxIcons - displayedApps.count)
    let displayedCats = Array(catTokens.prefix(remainingSlots))
    let shownCount = displayedApps.count + displayedCats.count
    let extraCount = max(0, totalCount - shownCount)

    HStack(alignment: .center, spacing: -5) {
      ForEach(displayedApps, id: \.self) { token in
        Label(token)
          .labelStyle(.iconOnly)
          .frame(width: 24, height: 24, alignment: .center)
          .background(Color.white)
          .clipShape(Circle())
          .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
      }
      ForEach(displayedCats, id: \.self) { token in
        Label(token)
          .labelStyle(.iconOnly)
          .frame(width: 24, height: 24, alignment: .center)
          .background(Color(red: 0.95, green: 0.95, blue: 0.96))
          .clipShape(Circle())
          .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
      }
      if extraCount > 0 {
        Text("+\(extraCount)")
          .font(.system(size: 9.5, weight: .bold))
          .foregroundColor(Color(red: 0.12, green: 0.10, blue: 0.11))
          .frame(minWidth: 24, minHeight: 24, alignment: .center)
          .padding(.horizontal, 4)
          .background(Color(red: 0.93, green: 0.91, blue: 0.90))
          .clipShape(Capsule())
          .overlay(Capsule().stroke(Color.white, lineWidth: 1.5))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignLeft ? .leading : .trailing)
    .background(Color.white)
    .ignoresSafeArea(.all)
  }
}

/// Renders a single real iOS App or Category icon from Apple's FamilyControls token.
@available(iOS 16.0, *)
struct NativeAppTokenIconView: View {
  @ObservedObject var manager = ScreenTimeManager.shared
  let tokenIndex: Int
  let isCategory: Bool

  var body: some View {
    Group {
      if isCategory {
        if tokenIndex >= 0 && tokenIndex < manager.orderedCategoryTokens.count {
          Label(manager.orderedCategoryTokens[tokenIndex])
            .labelStyle(.iconOnly)
            .scaleEffect(1.15)
        } else {
          Image(systemName: "square.grid.2x2.fill")
            .foregroundColor(Color(red: 0.43, green: 0.42, blue: 0.43))
        }
      } else {
        if tokenIndex >= 0 && tokenIndex < manager.orderedAppTokens.count {
          Label(manager.orderedAppTokens[tokenIndex])
            .labelStyle(.iconOnly)
            .scaleEffect(1.15)
        } else {
          Image(systemName: "app.fill")
            .foregroundColor(Color(red: 0.43, green: 0.42, blue: 0.43))
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    .background(Color.white)
    .ignoresSafeArea(.all)
  }
}

/// Renders a single real iOS App or Category name from Apple's FamilyControls token.
@available(iOS 16.0, *)
struct NativeAppTokenTitleView: View {
  @ObservedObject var manager = ScreenTimeManager.shared
  let tokenIndex: Int
  let isCategory: Bool

  var body: some View {
    Group {
      if isCategory {
        if tokenIndex >= 0 && tokenIndex < manager.orderedCategoryTokens.count {
          Label(manager.orderedCategoryTokens[tokenIndex])
            .labelStyle(.titleOnly)
            .font(.system(size: 13.5, weight: .semibold, design: .serif))
            .foregroundColor(Color(red: 0.106, green: 0.106, blue: 0.114))
            .lineLimit(1)
        } else {
          Text("Category \(tokenIndex + 1)")
            .font(.system(size: 13.5, weight: .semibold, design: .serif))
            .foregroundColor(Color(red: 0.106, green: 0.106, blue: 0.114))
            .lineLimit(1)
        }
      } else {
        if tokenIndex >= 0 && tokenIndex < manager.orderedAppTokens.count {
          Label(manager.orderedAppTokens[tokenIndex])
            .labelStyle(.titleOnly)
            .font(.system(size: 13.5, weight: .semibold, design: .serif))
            .foregroundColor(Color(red: 0.106, green: 0.106, blue: 0.114))
            .lineLimit(1)
        } else {
          Text("App \(tokenIndex + 1)")
            .font(.system(size: 13.5, weight: .semibold, design: .serif))
            .foregroundColor(Color(red: 0.106, green: 0.106, blue: 0.114))
            .lineLimit(1)
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .background(Color.white)
    .ignoresSafeArea(.all)
  }
}

#if canImport(DeviceActivity)
/// Hosts Apple's `DeviceActivityReport` view for full system-wide Screen Time reporting.
@available(iOS 16.0, *)
struct NativeDeviceActivityReportContainerView: View {
  let filter: DeviceActivityFilter

  init() {
    let calendar = Calendar.current
    let now = Date()
    let startOfDay = calendar.startOfDay(for: now)
    let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay.addingTimeInterval(86400)
    let interval = DateInterval(start: startOfDay, end: endOfDay)
    self.filter = DeviceActivityFilter(
      segment: .daily(during: interval),
      users: .all,
      devices: .init([.iPhone])
    )
  }

  var body: some View {
    DeviceActivityReport(
      DeviceActivityReport.Context("DailyScreenTime"),
      filter: filter
    )
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.white)
    .ignoresSafeArea(.all)
    .allowsHitTesting(false)
  }
}

/// Hosts Apple's `DeviceActivityReport` view for the full interactive Insights tab.
@available(iOS 16.0, *)
struct NativeInsightsReportContainerView: View {
  var body: some View {
    let calendar = Calendar.current
    let now = Date()
    let startOfToday = calendar.startOfDay(for: now)
    let weekday = calendar.component(.weekday, from: now) // 1 = Sunday ... 7 = Saturday
    let daysSinceSunday = max(0, weekday - 1)
    let startOfWeekSunday = calendar.date(byAdding: .day, value: -daysSinceSunday, to: startOfToday) ?? startOfToday
    let startOfLastWeekSunday = calendar.date(byAdding: .day, value: -7, to: startOfWeekSunday) ?? startOfWeekSunday.addingTimeInterval(-7 * 86400)
    let interval = DateInterval(start: startOfLastWeekSunday, end: now)
    let filter = DeviceActivityFilter(
      segment: .daily(during: interval),
      users: .all,
      devices: .init([.iPhone, .iPad])
    )
    DeviceActivityReport(
      DeviceActivityReport.Context("InsightsScreenTime"),
      filter: filter
    )
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.white)
    .ignoresSafeArea(.all)
  }
}

/// Hosts Apple's `DeviceActivityReport` view for the Deep Work Anchor card's "On Track to Save" column.
@available(iOS 16.0, *)
struct NativeAnchorTimeSavedContainerView: View {
  @State private var filter: DeviceActivityFilter = {
    let calendar = Calendar.current
    let now = Date()
    let startOfToday = calendar.startOfDay(for: now)
    let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday.addingTimeInterval(-86400)
    let interval = DateInterval(start: startOfYesterday, end: now)
    return DeviceActivityFilter(
      segment: .daily(during: interval),
      users: .all,
      devices: .init([.iPhone, .iPad])
    )
  }()

  var body: some View {
    DeviceActivityReport(
      DeviceActivityReport.Context("AnchorTimeSaved"),
      filter: filter
    )
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.white)
    .allowsHitTesting(false)
  }
}
#endif

class FamilyActivityPickerPlatformView: NSObject, FlutterPlatformView {
  private let containerView: UIView
  private var hostingController: UIViewController?

  init(frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) {
    self.containerView = UIView(frame: frame)
    self.containerView.backgroundColor = UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0)
    super.init()

    #if canImport(FamilyControls)
    if #available(iOS 16.0, *) {
      let swiftUIView = NativeFamilyActivityPickerView()
      let hosting = UIHostingController(rootView: swiftUIView)
      hosting.view.backgroundColor = UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0)
      hosting.view.translatesAutoresizingMaskIntoConstraints = false
      self.containerView.addSubview(hosting.view)

      NSLayoutConstraint.activate([
        hosting.view.topAnchor.constraint(equalTo: self.containerView.topAnchor),
        hosting.view.bottomAnchor.constraint(equalTo: self.containerView.bottomAnchor),
        hosting.view.leadingAnchor.constraint(equalTo: self.containerView.leadingAnchor),
        hosting.view.trailingAnchor.constraint(equalTo: self.containerView.trailingAnchor)
      ])
      self.hostingController = hosting
    }
    #endif
  }

  func view() -> UIView {
    return containerView
  }
}

class SelectedAppsIconsPlatformView: NSObject, FlutterPlatformView {
  private let containerView: UIView
  private var hostingController: UIViewController?

  init(frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) {
    self.containerView = UIView(frame: frame)
    self.containerView.backgroundColor = .white
    self.containerView.clipsToBounds = true
    super.init()

    #if canImport(FamilyControls)
    if #available(iOS 16.0, *) {
      let params = args as? [String: Any]
      let alignLeft = (params?["alignLeft"] as? Bool) ?? false
      let swiftUIView = NativeSelectedAppsIconsView(alignLeft: alignLeft)
      let hosting = UIHostingController(rootView: swiftUIView)
      if #available(iOS 16.4, *) {
        hosting.safeAreaRegions = []
      }
      hosting.view.backgroundColor = .white
      hosting.view.clipsToBounds = true
      hosting.view.insetsLayoutMarginsFromSafeArea = false
      hosting.view.translatesAutoresizingMaskIntoConstraints = false
      self.containerView.addSubview(hosting.view)

      NSLayoutConstraint.activate([
        hosting.view.topAnchor.constraint(equalTo: self.containerView.topAnchor),
        hosting.view.bottomAnchor.constraint(equalTo: self.containerView.bottomAnchor),
        hosting.view.leadingAnchor.constraint(equalTo: self.containerView.leadingAnchor),
        hosting.view.trailingAnchor.constraint(equalTo: self.containerView.trailingAnchor)
      ])
      self.hostingController = hosting
    }
    #endif
  }

  func view() -> UIView {
    return containerView
  }
}

class AppTokenIconPlatformView: NSObject, FlutterPlatformView {
  private let containerView: UIView
  private var hostingController: UIViewController?

  init(frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) {
    self.containerView = UIView(frame: frame)
    self.containerView.backgroundColor = .white
    self.containerView.clipsToBounds = true
    super.init()

    #if canImport(FamilyControls)
    if #available(iOS 16.0, *) {
      let params = args as? [String: Any]
      let index = (params?["index"] as? Int) ?? 0
      let isCategory = (params?["isCategory"] as? Bool) ?? false
      let swiftUIView = NativeAppTokenIconView(tokenIndex: index, isCategory: isCategory)
      let hosting = UIHostingController(rootView: swiftUIView)
      if #available(iOS 16.4, *) {
        hosting.safeAreaRegions = []
      }
      hosting.view.backgroundColor = .white
      hosting.view.clipsToBounds = true
      hosting.view.insetsLayoutMarginsFromSafeArea = false
      hosting.view.translatesAutoresizingMaskIntoConstraints = false
      self.containerView.addSubview(hosting.view)

      NSLayoutConstraint.activate([
        hosting.view.topAnchor.constraint(equalTo: self.containerView.topAnchor),
        hosting.view.bottomAnchor.constraint(equalTo: self.containerView.bottomAnchor),
        hosting.view.leadingAnchor.constraint(equalTo: self.containerView.leadingAnchor),
        hosting.view.trailingAnchor.constraint(equalTo: self.containerView.trailingAnchor)
      ])
      self.hostingController = hosting
    }
    #endif
  }

  func view() -> UIView {
    return containerView
  }
}

class AppTokenTitlePlatformView: NSObject, FlutterPlatformView {
  private let containerView: UIView
  private var hostingController: UIViewController?

  init(frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) {
    self.containerView = UIView(frame: frame)
    self.containerView.backgroundColor = .white
    self.containerView.clipsToBounds = true
    super.init()

    #if canImport(FamilyControls)
    if #available(iOS 16.0, *) {
      let params = args as? [String: Any]
      let index = (params?["index"] as? Int) ?? 0
      let isCategory = (params?["isCategory"] as? Bool) ?? false
      let swiftUIView = NativeAppTokenTitleView(tokenIndex: index, isCategory: isCategory)
      let hosting = UIHostingController(rootView: swiftUIView)
      if #available(iOS 16.4, *) {
        hosting.safeAreaRegions = []
      }
      hosting.view.backgroundColor = .white
      hosting.view.clipsToBounds = true
      hosting.view.insetsLayoutMarginsFromSafeArea = false
      hosting.view.translatesAutoresizingMaskIntoConstraints = false
      self.containerView.addSubview(hosting.view)

      NSLayoutConstraint.activate([
        hosting.view.topAnchor.constraint(equalTo: self.containerView.topAnchor),
        hosting.view.bottomAnchor.constraint(equalTo: self.containerView.bottomAnchor),
        hosting.view.leadingAnchor.constraint(equalTo: self.containerView.leadingAnchor),
        hosting.view.trailingAnchor.constraint(equalTo: self.containerView.trailingAnchor)
      ])
      self.hostingController = hosting
    }
    #endif
  }

  func view() -> UIView {
    return containerView
  }
}

class DeviceActivityContainerView: UIView {
  weak var hostedView: UIView?
  private var lastLaidOutSize: CGSize = .zero

  override func didMoveToSuperview() {
    super.didMoveToSuperview()
    // Disable touch interception on FlutterTouchInterceptingView so scroll gestures
    // starting on the Screen Time card go directly to FlutterView without delay.
    superview?.isUserInteractionEnabled = false
  }

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    return nil
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let hostedView = hostedView else { return }
    let currentSize = bounds.size
    guard currentSize.width > 1, currentSize.height > 1 else { return }
    if currentSize != lastLaidOutSize || hostedView.frame.size != currentSize {
      lastLaidOutSize = currentSize
      hostedView.frame = CGRect(origin: .zero, size: currentSize)
    }
  }
}

class DeviceActivityReportPlatformView: NSObject, FlutterPlatformView {
  private let containerView: DeviceActivityContainerView
  private var hostingController: UIViewController?

  init(frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) {
    self.containerView = DeviceActivityContainerView(frame: frame)
    self.containerView.backgroundColor = .white
    self.containerView.isOpaque = true
    self.containerView.clipsToBounds = true
    self.containerView.isUserInteractionEnabled = false
    super.init()

    #if canImport(DeviceActivity)
    if #available(iOS 16.0, *) {
      let swiftUIView = NativeDeviceActivityReportContainerView()
      let hosting = UIHostingController(rootView: swiftUIView)
      hosting.sizingOptions = []
      if #available(iOS 16.4, *) {
        hosting.safeAreaRegions = []
      }
      hosting.view.isUserInteractionEnabled = false
      hosting.view.backgroundColor = .white
      hosting.view.isOpaque = true
      hosting.view.clipsToBounds = true
      hosting.view.insetsLayoutMarginsFromSafeArea = false
      hosting.view.translatesAutoresizingMaskIntoConstraints = true
      self.containerView.addSubview(hosting.view)
      self.containerView.hostedView = hosting.view
      if frame.width > 1 && frame.height > 1 {
        hosting.view.frame = CGRect(origin: .zero, size: frame.size)
      }
      self.hostingController = hosting
    }
    #endif
  }

  func view() -> UIView {
    return containerView
  }
}

class InsightsActivityReportPlatformView: NSObject, FlutterPlatformView {
  private let containerView: UIView
  private var hostingController: UIViewController?

  init(frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) {
    self.containerView = UIView(frame: frame)
    self.containerView.backgroundColor = .white
    self.containerView.clipsToBounds = true
    self.containerView.isUserInteractionEnabled = true
    super.init()

    #if canImport(DeviceActivity)
    if #available(iOS 16.0, *) {
      let swiftUIView = NativeInsightsReportContainerView()
      let hosting = UIHostingController(rootView: swiftUIView)
      hosting.view.isUserInteractionEnabled = true
      if #available(iOS 16.4, *) {
        hosting.safeAreaRegions = []
      }
      hosting.view.backgroundColor = .white
      hosting.view.clipsToBounds = true
      hosting.view.insetsLayoutMarginsFromSafeArea = false
      hosting.view.translatesAutoresizingMaskIntoConstraints = false
      self.containerView.addSubview(hosting.view)

      NSLayoutConstraint.activate([
        hosting.view.topAnchor.constraint(equalTo: self.containerView.topAnchor),
        hosting.view.bottomAnchor.constraint(equalTo: self.containerView.bottomAnchor),
        hosting.view.leadingAnchor.constraint(equalTo: self.containerView.leadingAnchor),
        hosting.view.trailingAnchor.constraint(equalTo: self.containerView.trailingAnchor)
      ])
      self.hostingController = hosting
    }
    #endif
  }

  func view() -> UIView {
    return containerView
  }
}

class AnchorTimeSavedPlatformView: NSObject, FlutterPlatformView {
  private let containerView: UIView
  private var hostingController: UIViewController?

  init(frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) {
    self.containerView = UIView(frame: frame)
    self.containerView.backgroundColor = .white
    self.containerView.clipsToBounds = true
    self.containerView.isUserInteractionEnabled = false
    super.init()

    #if canImport(DeviceActivity)
    if #available(iOS 16.0, *) {
      let swiftUIView = NativeAnchorTimeSavedContainerView()
      let hosting = UIHostingController(rootView: swiftUIView)
      hosting.view.isUserInteractionEnabled = false
      if #available(iOS 16.4, *) {
        hosting.safeAreaRegions = []
      }
      hosting.view.backgroundColor = .white
      hosting.view.clipsToBounds = true
      hosting.view.insetsLayoutMarginsFromSafeArea = false
      hosting.view.translatesAutoresizingMaskIntoConstraints = false
      self.containerView.addSubview(hosting.view)

      NSLayoutConstraint.activate([
        hosting.view.topAnchor.constraint(equalTo: self.containerView.topAnchor),
        hosting.view.bottomAnchor.constraint(equalTo: self.containerView.bottomAnchor),
        hosting.view.leadingAnchor.constraint(equalTo: self.containerView.leadingAnchor),
        hosting.view.trailingAnchor.constraint(equalTo: self.containerView.trailingAnchor)
      ])
      self.hostingController = hosting
    }
    #endif
  }

  func view() -> UIView {
    return containerView
  }
}

class FamilyActivityPickerFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return FamilyActivityPickerPlatformView(
      frame: frame,
      viewIdentifier: viewId,
      arguments: args
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

class SelectedAppsIconsFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return SelectedAppsIconsPlatformView(
      frame: frame,
      viewIdentifier: viewId,
      arguments: args
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

class AppTokenIconFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return AppTokenIconPlatformView(
      frame: frame,
      viewIdentifier: viewId,
      arguments: args
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

class AppTokenTitleFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return AppTokenTitlePlatformView(
      frame: frame,
      viewIdentifier: viewId,
      arguments: args
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

@available(iOS 16.0, *)
func extractAppName(from token: ApplicationToken) -> String? {
  // Method 1: Check known app names in app_names.json
  if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ScreenTimeManager.appGroupId) {
    let namesURL = containerURL.appendingPathComponent("app_names.json")
    if let data = try? Data(contentsOf: namesURL),
       let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
      if let encoded = try? PropertyListEncoder().encode(token) {
        let key = "app:" + encoded.base64EncodedString()
        if let name = dict[key], !name.isEmpty, name != "App", name != "This app" {
          return name
        }
      }
      if let last = dict["last"], !last.isEmpty, last != "App", last != "This app" {
        return last
      }
    }
  }

  // Method 2: Check shared UserDefaults
  let sharedDefaults = UserDefaults(suiteName: ScreenTimeManager.appGroupId)
  if let encoded = try? PropertyListEncoder().encode(token) {
    let key = "app:" + encoded.base64EncodedString()
    if let names = sharedDefaults?.dictionary(forKey: "oruv_blocked_token_names") as? [String: String],
       let name = names[key], !name.isEmpty, name != "App" {
      return name
    }
  }
  if let last = sharedDefaults?.string(forKey: "oruv_last_shielded_app_name"), !last.isEmpty, last != "App" {
    return last
  }

  // Method 3: Inspect hosting controller view hierarchy & accessibility
  let controller = UIHostingController(rootView: Label(token).labelStyle(.titleOnly))
  controller.overrideUserInterfaceStyle = .light
  let view = controller.view!
  view.frame = CGRect(x: 0, y: 0, width: 300, height: 100)
  view.layoutIfNeeded()

  func findText(in uiview: UIView) -> String? {
    if let label = uiview.accessibilityLabel, !label.isEmpty, label != "App", label != "This app" {
      return label
    }
    if let uilabel = uiview as? UILabel, let text = uilabel.text, !text.isEmpty, text != "App" {
      return text
    }
    for sub in uiview.subviews {
      if let found = findText(in: sub) {
        return found
      }
    }
    return nil
  }

  if let found = findText(in: view) {
    return found
  }

  return nil
}

/// Renders a single raw FamilyControls title slot with width=0 so FamilyControlsAgent
/// uses `Double.nan` for `UISTextLineDrawing` and returns the exact `CTLineGetTypographicBounds`
/// as `_UISlotView.intrinsicContentSize` without trailing whitespace.
@available(iOS 16.0, *)
struct SingleSlotTokenView: View {
  @ObservedObject var manager = ScreenTimeManager.shared

  var body: some View {
    Group {
      if let appToken = manager.mostBlockedAppToken {
        Label(appToken)
          .labelStyle(.titleOnly)
      } else if let catToken = manager.mostBlockedCategoryToken {
        Label(catToken)
          .labelStyle(.titleOnly)
      }
    }
    .frame(width: 0, height: 25, alignment: .topLeading)
    .environment(\.sizeCategory, .extraSmall)
    .environment(\.colorScheme, .light)
  }
}

/// Custom UIKit container that extracts `_UISlotView.intrinsicContentSize` (exact pixel width & height
/// of the app name from `FamilyControlsAgent`), renders 4 sub-pixel-offset copies for a crisp bold weight,
/// scales the slot so its height matches `"Blocked"` 1:1, and centers `"<AppName> Blocked"` with zero gap.
@available(iOS 16.0, *)
class MostBlockedAppTitleContainerView: UIView {
  private let slotWrapperView = UIView()
  private var hostingControllers: [UIHostingController<SingleSlotTokenView>] = []
  private var slotViews: [UIView] = []
  private let blockedLabel = UILabel()
  private var layoutTimer: Timer?
  private var cancellables = Set<AnyCancellable>()

  // Sub-pixel offsets in unscaled slot coordinates (14pt SF Pro) to synthesize SF Pro Bold weight
  private let boldOffsets: [CGPoint] = [
    CGPoint(x: 0.0, y: 0.0),
    CGPoint(x: 0.45, y: 0.0),
    CGPoint(x: 0.90, y: 0.0),
    CGPoint(x: 0.45, y: 0.20)
  ]

  override init(frame: CGRect) {
    super.init(frame: frame)
    setupViews()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    setupViews()
  }

  private func setupViews() {
    backgroundColor = .white
    clipsToBounds = true
    isUserInteractionEnabled = false
    overrideUserInterfaceStyle = .light

    slotWrapperView.backgroundColor = .clear
    slotWrapperView.clipsToBounds = false
    slotWrapperView.layer.anchorPoint = CGPoint(x: 0, y: 0)
    addSubview(slotWrapperView)

    for offset in boldOffsets {
      let hosting = UIHostingController(rootView: SingleSlotTokenView())
      hosting.overrideUserInterfaceStyle = .light
      if #available(iOS 16.4, *) {
        hosting.safeAreaRegions = []
      }
      hosting.view.backgroundColor = .clear
      hosting.view.clipsToBounds = false
      hosting.view.insetsLayoutMarginsFromSafeArea = false
      hosting.view.frame = CGRect(x: offset.x, y: offset.y, width: 0, height: 25)
      slotWrapperView.addSubview(hosting.view)
      hostingControllers.append(hosting)
    }

    blockedLabel.text = "Blocked"
    blockedLabel.font = UIFont.systemFont(ofSize: 11.5, weight: .regular)
    blockedLabel.textColor = UIColor(red: 0.106, green: 0.106, blue: 0.114, alpha: 1.0)
    blockedLabel.backgroundColor = .clear
    blockedLabel.numberOfLines = 1
    blockedLabel.sizeToFit()
    addSubview(blockedLabel)

    ScreenTimeManager.shared.$mostBlockedAppToken
      .receive(on: RunLoop.main)
      .sink { [weak self] _ in
        self?.resetAndPollSlotMetrics()
      }
      .store(in: &cancellables)

    ScreenTimeManager.shared.$mostBlockedCategoryToken
      .receive(on: RunLoop.main)
      .sink { [weak self] _ in
        self?.resetAndPollSlotMetrics()
      }
      .store(in: &cancellables)

    startPollingSlotMetrics()
  }

  private func resetAndPollSlotMetrics() {
    slotViews.removeAll()
    for (index, hosting) in hostingControllers.enumerated() {
      let offset = boldOffsets[index]
      hosting.view.frame = CGRect(x: offset.x, y: offset.y, width: 0, height: 25)
      hosting.view.setNeedsLayout()
    }
    startPollingSlotMetrics()
  }

  private func startPollingSlotMetrics() {
    layoutTimer?.invalidate()
    var ticks = 0
    layoutTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] timer in
      guard let self = self else {
        timer.invalidate()
        return
      }
      ticks += 1
      self.prepareSlotHierarchyIfNeeded()
      self.updateExactLayout()
      if ticks > 60 {
        timer.invalidate()
      }
    }
  }

  private func findSlotView(in root: UIView) -> UIView? {
    let typeName = String(describing: type(of: root))
    if typeName.contains("SlotView") {
      return root
    }
    for sub in root.subviews {
      if let found = findSlotView(in: sub) {
        return found
      }
    }
    return nil
  }

  private func disableClippingRecursively(in view: UIView) {
    view.clipsToBounds = false
    view.backgroundColor = .clear
    for sub in view.subviews {
      disableClippingRecursively(in: sub)
    }
  }

  private func prepareSlotHierarchyIfNeeded() {
    for hosting in hostingControllers {
      disableClippingRecursively(in: hosting.view)
    }

    if slotViews.count < hostingControllers.count {
      slotViews.removeAll()
      for hosting in hostingControllers {
        hosting.view.layoutIfNeeded()
        if let slot = findSlotView(in: hosting.view) {
          // Deactivate trailing/bottom/width/height constraints on FamilyActivitySlot so _UISlotView
          // sizes itself strictly to its intrinsicContentSize (CTLineGetTypographicBounds of the app name).
          if let familySlot = slot.superview {
            for constraint in familySlot.constraints {
              if constraint.firstItem === slot || constraint.secondItem === slot {
                let a1 = constraint.firstAttribute
                let a2 = constraint.secondAttribute
                if a1 == .trailing || a1 == .right || a1 == .bottom || a1 == .width || a1 == .height ||
                   a2 == .trailing || a2 == .right || a2 == .bottom || a2 == .width || a2 == .height {
                  constraint.isActive = false
                }
              }
            }
            familySlot.setNeedsLayout()
            familySlot.layoutIfNeeded()
          }
          slot.setContentHuggingPriority(.required, for: .horizontal)
          slot.setContentHuggingPriority(.required, for: .vertical)
          slot.setContentCompressionResistancePriority(.required, for: .horizontal)
          slot.setContentCompressionResistancePriority(.required, for: .vertical)
          slotViews.append(slot)
        }
      }
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    prepareSlotHierarchyIfNeeded()
    updateExactLayout()
  }

  private func updateExactLayout() {
    guard bounds.width > 0, bounds.height > 0 else { return }

    let hasToken = ScreenTimeManager.shared.mostBlockedAppToken != nil ||
                   ScreenTimeManager.shared.mostBlockedCategoryToken != nil

    blockedLabel.text = hasToken ? "Blocked" : "Urges Blocked"
    blockedLabel.sizeToFit()
    let blockedSize = blockedLabel.intrinsicContentSize

    guard hasToken, let primarySlot = slotViews.first else {
      slotWrapperView.isHidden = true
      blockedLabel.frame = CGRect(
        x: (bounds.width - blockedSize.width) / 2.0,
        y: (bounds.height - blockedSize.height) / 2.0,
        width: blockedSize.width,
        height: blockedSize.height
      )
      return
    }

    for slot in slotViews {
      slot.superview?.layoutIfNeeded()
      slot.layoutIfNeeded()
    }

    let intrinsic = primarySlot.intrinsicContentSize
    let rawWidth = max(intrinsic.width, primarySlot.bounds.width)
    let rawHeight = max(intrinsic.height, primarySlot.bounds.height)

    guard rawWidth > 1.0, rawHeight > 1.0 else {
      return
    }

    slotWrapperView.isHidden = false

    // Normalize each hosting.view origin so its _UISlotView sits at exact `boldOffsets[i]` inside slotWrapperView
    for (index, hosting) in hostingControllers.enumerated() {
      guard index < slotViews.count else { continue }
      let slot = slotViews[index]
      let offset = boldOffsets[index]
      let slotOriginInHosting = slot.convert(CGPoint.zero, to: hosting.view)
      hosting.view.frame = CGRect(
        x: offset.x - slotOriginInHosting.x,
        y: offset.y - slotOriginInHosting.y,
        width: 0,
        height: 25
      )
    }

    // Scale the slot so its rendered height is 100% identical to `blockedLabel`'s height
    var scale = blockedSize.height / rawHeight
    let rawBoldWidth = rawWidth + 0.90
    let spacing: CGFloat = 3.5

    let maxTotalWidth = max(20.0, bounds.width - 2.0)
    if (rawBoldWidth * scale) + spacing + blockedSize.width > maxTotalWidth {
      let availableForApp = max(16.0, maxTotalWidth - spacing - blockedSize.width)
      scale = availableForApp / rawBoldWidth
    }

    let finalAppWidth = rawBoldWidth * scale
    let finalAppHeight = rawHeight * scale
    let totalWidth = finalAppWidth + spacing + blockedSize.width
    let startX = max(0.0, (bounds.width - totalWidth) / 2.0)
    let appY = (bounds.height - finalAppHeight) / 2.0
    let blockedY = (bounds.height - blockedSize.height) / 2.0

    slotWrapperView.transform = .identity
    slotWrapperView.bounds = CGRect(x: 0, y: 0, width: rawBoldWidth, height: rawHeight)
    slotWrapperView.layer.position = CGPoint(x: startX, y: appY)
    slotWrapperView.transform = CGAffineTransform(scaleX: scale, y: scale)

    blockedLabel.frame = CGRect(
      x: startX + finalAppWidth + spacing,
      y: blockedY,
      width: blockedSize.width,
      height: blockedSize.height
    )
  }

  deinit {
    layoutTimer?.invalidate()
  }
}

class MostBlockedAppTitlePlatformView: NSObject, FlutterPlatformView {
  private let containerView: UIView

  init(frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) {
    #if canImport(FamilyControls)
    if #available(iOS 16.0, *) {
      self.containerView = MostBlockedAppTitleContainerView(frame: frame)
    } else {
      self.containerView = UIView(frame: frame)
    }
    #else
    self.containerView = UIView(frame: frame)
    #endif
    super.init()
  }

  func view() -> UIView {
    return containerView
  }
}

class MostBlockedAppTitleFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return MostBlockedAppTitlePlatformView(
      frame: frame,
      viewIdentifier: viewId,
      arguments: args
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

class DeviceActivityReportFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return DeviceActivityReportPlatformView(
      frame: frame,
      viewIdentifier: viewId,
      arguments: args
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

class InsightsActivityReportFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return InsightsActivityReportPlatformView(
      frame: frame,
      viewIdentifier: viewId,
      arguments: args
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

class AnchorTimeSavedFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return AnchorTimeSavedPlatformView(
      frame: frame,
      viewIdentifier: viewId,
      arguments: args
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}
#endif

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var isConfigured = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let controller = window?.rootViewController as? FlutterViewController {
      configureChannels(for: controller)
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    super.applicationDidBecomeActive(application)
    #if canImport(FamilyControls)
    if #available(iOS 16.0, *) {
      // The redesign's engine owns blocking now (see OruvShieldEngine.swift).
      OruvShieldEngine.shared.didBecomeActive()
    }
    #endif
  }

  // MARK: - UISceneSession Lifecycle

  override func application(
    _ application: UIApplication,
    configurationForConnecting connectingSceneSession: UISceneSession,
    options: UIScene.ConnectionOptions
  ) -> UISceneConfiguration {
    let configuration = UISceneConfiguration(
      name: "Default Configuration",
      sessionRole: connectingSceneSession.role
    )
    configuration.delegateClass = SceneDelegate.self
    return configuration
  }

  func configureChannels(for controller: FlutterViewController) {
    guard !isConfigured else { return }
    isConfigured = true

    GeneratedPluginRegistrant.register(with: controller)

    let screenTimeChannel = FlutterMethodChannel(
      name: "oruv/screen_time",
      binaryMessenger: controller.binaryMessenger
    )

      #if canImport(FamilyControls)
      if #available(iOS 16.0, *) {
        // The legacy ScreenTimeManager is no longer started; it would
        // re-register the old app's schedules. OruvShieldEngine replaces it.
        OruvShieldEngine.shared.attach(to: controller)
      }
      if let registrar = controller.registrar(forPlugin: "OruvFamilyActivityPicker") {
        let pickerFactory = FamilyActivityPickerFactory(messenger: registrar.messenger())
        registrar.register(pickerFactory, withId: "oruv/family_activity_picker")

        let iconsFactory = SelectedAppsIconsFactory(messenger: registrar.messenger())
        registrar.register(iconsFactory, withId: "oruv/selected_apps_icons")

        let singleIconFactory = AppTokenIconFactory(messenger: registrar.messenger())
        registrar.register(singleIconFactory, withId: "oruv/app_token_icon")

        let singleTitleFactory = AppTokenTitleFactory(messenger: registrar.messenger())
        registrar.register(singleTitleFactory, withId: "oruv/app_token_title")

        let reportFactory = DeviceActivityReportFactory(messenger: registrar.messenger())
        registrar.register(reportFactory, withId: "oruv/device_activity_report")

        let insightsReportFactory = InsightsActivityReportFactory(messenger: registrar.messenger())
        registrar.register(insightsReportFactory, withId: "oruv/insights_activity_report")

        let anchorTimeSavedFactory = AnchorTimeSavedFactory(messenger: registrar.messenger())
        registrar.register(anchorTimeSavedFactory, withId: "oruv/anchor_time_saved")

        let mostBlockedTitleFactory = MostBlockedAppTitleFactory(messenger: registrar.messenger())
        registrar.register(mostBlockedTitleFactory, withId: "oruv/most_blocked_app_title")
      }
      #endif

      screenTimeChannel.setMethodCallHandler { call, result in
        #if canImport(FamilyControls)
        if #available(iOS 16.0, *) {
          switch call.method {
          case "requestAuthorization":
            Task {
              do {
                try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
                let isApproved = AuthorizationCenter.shared.authorizationStatus == .approved
                DispatchQueue.main.async {
                  ScreenTimeManager.shared.startDailyDeviceActivityMonitoring()
                  ScreenTimeManager.shared.syncScheduleMonitors()
                  ScreenTimeManager.shared.notifyFlutter()
                  result([
                    "authorized": isApproved
                  ])
                }
              } catch {
                DispatchQueue.main.async {
                  result([
                    "authorized": false,
                    "error": error.localizedDescription
                  ])
                }
              }
            }
          case "checkAuthorizationStatus":
            let isApproved = AuthorizationCenter.shared.authorizationStatus == .approved
            result([
              "authorized": isApproved
            ])
          case "getBlockedAttempts":
            let sharedDefaults = UserDefaults(suiteName: ScreenTimeManager.appGroupId)

            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            let todayStr = formatter.string(from: Date())

            var topTokenKey = ""
            var appName = ""
            var count = 0
            var total = 0

            // 1. Read from shared App Group JSON file written by ShieldActionExtension
            if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ScreenTimeManager.appGroupId) {
              let fileURL = containerURL.appendingPathComponent("blocked_attempts.json")
              if let data = try? Data(contentsOf: fileURL),
                 let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                 (json["date"] as? String) == todayStr {
                topTokenKey = (json["mostBlockedTokenKey"] as? String) ?? ""
                appName = (json["mostBlockedAppName"] as? String) ?? ""
                count = (json["mostBlockedCount"] as? Int) ?? 0
                total = (json["total"] as? Int) ?? 0
              }
            }

            // 2. Fallback to UserDefaults if file was not found
            if count == 0 && sharedDefaults?.string(forKey: "oruv_blocked_attempts_date") == todayStr {
              let tokenCounts = (sharedDefaults?.dictionary(forKey: "oruv_blocked_token_counts") as? [String: Int]) ?? [:]
              if let mostBlocked = tokenCounts.max(by: { $0.value < $1.value }) {
                topTokenKey = mostBlocked.key
                count = mostBlocked.value
                total = tokenCounts.values.reduce(0, +)
              } else {
                topTokenKey = sharedDefaults?.string(forKey: "oruv_most_blocked_token_key") ?? ""
                count = sharedDefaults?.integer(forKey: "oruv_most_blocked_app_count") ?? 0
                total = sharedDefaults?.integer(forKey: "oruv_total_blocked_today") ?? 0
              }
              appName = sharedDefaults?.string(forKey: "oruv_most_blocked_app_name") ?? ""
            }

            // 3. Decode the ApplicationToken or ActivityCategoryToken so SwiftUI Label(token) can render its real name
            if topTokenKey.hasPrefix("app:") {
              let base64 = String(topTokenKey.dropFirst(4))
              if let data = Data(base64Encoded: base64),
                 let token = try? PropertyListDecoder().decode(ApplicationToken.self, from: data) {
                if ScreenTimeManager.shared.mostBlockedAppToken != token {
                  ScreenTimeManager.shared.mostBlockedAppToken = token
                }
                if ScreenTimeManager.shared.mostBlockedCategoryToken != nil {
                  ScreenTimeManager.shared.mostBlockedCategoryToken = nil
                }
                if appName.isEmpty, let resolved = Application(token: token).localizedDisplayName, !resolved.isEmpty {
                  appName = resolved
                }
              }
            } else if topTokenKey.hasPrefix("cat:") {
              let base64 = String(topTokenKey.dropFirst(4))
              if let data = Data(base64Encoded: base64),
                 let token = try? PropertyListDecoder().decode(ActivityCategoryToken.self, from: data) {
                if ScreenTimeManager.shared.mostBlockedCategoryToken != token {
                  ScreenTimeManager.shared.mostBlockedCategoryToken = token
                }
                if ScreenTimeManager.shared.mostBlockedAppToken != nil {
                  ScreenTimeManager.shared.mostBlockedAppToken = nil
                }
                if appName.isEmpty, let resolved = ActivityCategory(token: token).localizedDisplayName, !resolved.isEmpty {
                  appName = resolved
                }
              }
            } else if topTokenKey.hasPrefix("web:") {
              if ScreenTimeManager.shared.mostBlockedAppToken != nil {
                ScreenTimeManager.shared.mostBlockedAppToken = nil
              }
              if ScreenTimeManager.shared.mostBlockedCategoryToken != nil {
                ScreenTimeManager.shared.mostBlockedCategoryToken = nil
              }
              let base64 = String(topTokenKey.dropFirst(4))
              if let data = Data(base64Encoded: base64),
                 let token = try? PropertyListDecoder().decode(WebDomainToken.self, from: data),
                 appName.isEmpty,
                 let domain = WebDomain(token: token).domain {
                appName = domain
              }
            } else if count == 0 {
              if ScreenTimeManager.shared.mostBlockedAppToken != nil {
                ScreenTimeManager.shared.mostBlockedAppToken = nil
              }
              if ScreenTimeManager.shared.mostBlockedCategoryToken != nil {
                ScreenTimeManager.shared.mostBlockedCategoryToken = nil
              }
            }

            // 4. Resolve app name from in-memory cache, shared app_names.json, token dictionary, or last shielded app name
            if appName.isEmpty, !topTokenKey.isEmpty,
               let cached = ScreenTimeManager.shared.resolvedTokenNamesCache[topTokenKey], !cached.isEmpty {
              appName = cached
            }
            if appName.isEmpty {
              if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ScreenTimeManager.appGroupId) {
                let namesURL = containerURL.appendingPathComponent("app_names.json")
                if let data = try? Data(contentsOf: namesURL),
                   let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
                  appName = dict[topTokenKey] ?? dict["last"] ?? ""
                }
              }
            }
            if appName.isEmpty {
              let savedTokenNames = (sharedDefaults?.dictionary(forKey: "oruv_blocked_token_names") as? [String: String]) ?? [:]
              appName = savedTokenNames[topTokenKey]
                ?? sharedDefaults?.string(forKey: "oruv_most_blocked_app_name")
                ?? ""
            }

            // 5. If still empty and not yet attempted for this token key, inspect the native token view once
            if appName.isEmpty,
               !topTokenKey.isEmpty,
               ScreenTimeManager.shared.resolvedTokenNamesCache[topTokenKey] == nil,
               let token = ScreenTimeManager.shared.mostBlockedAppToken {
              let resolved = extractAppName(from: token) ?? ""
              ScreenTimeManager.shared.resolvedTokenNamesCache[topTokenKey] = resolved
              if !resolved.isEmpty {
                appName = resolved
                sharedDefaults?.set(resolved, forKey: "oruv_most_blocked_app_name")
                if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ScreenTimeManager.appGroupId) {
                  let fileURL = containerURL.appendingPathComponent("blocked_attempts.json")
                  if let data = try? Data(contentsOf: fileURL),
                     var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    json["mostBlockedAppName"] = resolved
                    if let updated = try? JSONSerialization.data(withJSONObject: json, options: []) {
                      ScreenTimeManager.writeProtectedAppGroupData(updated, to: fileURL)
                    }
                  }
                }
              }
            } else if !appName.isEmpty, !topTokenKey.isEmpty {
              ScreenTimeManager.shared.resolvedTokenNamesCache[topTokenKey] = appName
            }

            let hasNativeToken = (ScreenTimeManager.shared.mostBlockedAppToken != nil
              || ScreenTimeManager.shared.mostBlockedCategoryToken != nil)

            result([
              "appName": appName,
              "count": count,
              "totalAttempts": total,
              "hasNativeToken": hasNativeToken
            ])
          case "resetBlockedAttempts":
            ScreenTimeManager.clearAppGroupTelemetryAndCache(includeMetrics: false)
            ScreenTimeManager.shared.resolvedTokenNamesCache.removeAll()
            ScreenTimeManager.shared.mostBlockedAppToken = nil
            ScreenTimeManager.shared.mostBlockedCategoryToken = nil
            result(true)
          case "resetLocalState":
            let args = call.arguments as? [String: Any]
            let clearSelection = (args?["clearSelection"] as? Bool) ?? true
            ScreenTimeManager.shared.resetLocalState(clearSelection: clearSelection)
            result(true)
          case "getDailyScreenTime":
            let isApproved = AuthorizationCenter.shared.authorizationStatus == .approved
            let appsCount = ScreenTimeManager.shared.orderedAppTokens.count
            let categoriesCount = ScreenTimeManager.shared.orderedCategoryTokens.count
            let domainsCount = ScreenTimeManager.shared.activitySelection.webDomainTokens.count
            let sharedDefaults = UserDefaults(suiteName: ScreenTimeManager.appGroupId)
            sharedDefaults?.synchronize()
            var cachedTotalMinutes = sharedDefaults?.integer(forKey: "oruv_daily_total_minutes") ?? 0
            var cachedYesterdayMinutes = sharedDefaults?.integer(forKey: "oruv_yesterday_total_minutes") ?? 0
            var cachedTimeSavedText = sharedDefaults?.string(forKey: "oruv_time_saved_text") ?? ""
            var cachedTimeSavedLabel = sharedDefaults?.string(forKey: "oruv_time_saved_label") ?? ""
            var cachedIsSavingTime: Bool? = nil
            if let ist = sharedDefaults?.object(forKey: "oruv_is_saving_time") as? Bool {
              cachedIsSavingTime = ist
            } else if let num = sharedDefaults?.object(forKey: "oruv_is_saving_time") as? NSNumber {
              cachedIsSavingTime = num.boolValue
            }
            var cachedApps = (sharedDefaults?.array(forKey: "oruv_daily_apps") as? [[String: Any]]) ?? []

            if let insightsText = sharedDefaults?.string(forKey: "oruv_insights_time_saved_text"), !insightsText.isEmpty {
              cachedTimeSavedText = insightsText
            }
            if let insightsLabel = sharedDefaults?.string(forKey: "oruv_insights_time_saved_label"), !insightsLabel.isEmpty {
              cachedTimeSavedLabel = insightsLabel
            }
            if let insightsIsSaving = sharedDefaults?.object(forKey: "oruv_insights_is_saving_time") as? Bool {
              cachedIsSavingTime = insightsIsSaving
            }
            if let insightsYesterday = sharedDefaults?.object(forKey: "oruv_insights_yesterday_minutes") as? Int, insightsYesterday > 0 {
              cachedYesterdayMinutes = insightsYesterday
            }
            if let insightsToday = sharedDefaults?.object(forKey: "oruv_insights_today_minutes") as? Int, insightsToday > 0 {
              cachedTotalMinutes = insightsToday
            }

            if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ScreenTimeManager.appGroupId) {
              let statsURL = containerURL.appendingPathComponent("screen_time_stats.json")
              if let data = try? Data(contentsOf: statsURL),
                 let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let tm = json["insightsTodayMinutes"] as? Int, tm > 0 {
                  cachedTotalMinutes = tm
                } else if let tm = json["totalMinutes"] as? Int, tm > 0 {
                  cachedTotalMinutes = tm
                }
                if let ym = json["insightsYesterdayMinutes"] as? Int, ym > 0 {
                  cachedYesterdayMinutes = ym
                } else if let ym = json["yesterdayTotalMinutes"] as? Int, ym > 0 {
                  cachedYesterdayMinutes = ym
                }
                if let tst = json["insightsTimeSavedText"] as? String, !tst.isEmpty {
                  cachedTimeSavedText = tst
                } else if let tst = json["timeSavedText"] as? String, !tst.isEmpty {
                  cachedTimeSavedText = tst
                }
                if let tsl = json["insightsTimeSavedLabel"] as? String, !tsl.isEmpty {
                  cachedTimeSavedLabel = tsl
                } else if let tsl = json["timeSavedLabel"] as? String, !tsl.isEmpty {
                  cachedTimeSavedLabel = tsl
                }
                if let ist = json["insightsIsSavingTime"] as? Bool {
                  cachedIsSavingTime = ist
                } else if let ist = json["isSavingTime"] as? Bool {
                  cachedIsSavingTime = ist
                }
              }
            }

            if cachedTimeSavedLabel.lowercased().contains("over") || cachedTimeSavedLabel.lowercased().contains("more") {
              cachedIsSavingTime = false
            } else if cachedTimeSavedLabel.lowercased().contains("save") || cachedTimeSavedLabel.lowercased().contains("track") {
              cachedIsSavingTime = true
            } else if cachedYesterdayMinutes > 0 && cachedTotalMinutes > 0 {
              cachedIsSavingTime = cachedYesterdayMinutes >= cachedTotalMinutes
            }

            if cachedTimeSavedText.isEmpty && cachedTotalMinutes > 0 {
              let baseline = cachedYesterdayMinutes > 0 ? cachedYesterdayMinutes : 300
              let diff = abs(baseline - cachedTotalMinutes)
              let hours = diff / 60
              let mins = diff % 60
              if hours > 0 {
                cachedTimeSavedText = "\(hours)h \(mins)m"
              } else {
                cachedTimeSavedText = "\(mins)m"
              }
              if cachedTotalMinutes > baseline {
                cachedTimeSavedLabel = "Over Yest."
                cachedIsSavingTime = false
              } else {
                cachedTimeSavedLabel = "On Track to Save"
                cachedIsSavingTime = true
              }
            }

            result([
              "authorized": isApproved,
              "appsCount": appsCount,
              "categoriesCount": categoriesCount,
              "domainsCount": domainsCount,
              "totalMinutes": cachedTotalMinutes,
              "yesterdayTotalMinutes": cachedYesterdayMinutes,
              "timeSavedText": cachedTimeSavedText,
              "timeSavedLabel": cachedTimeSavedLabel,
              "isSavingTime": cachedIsSavingTime,
              "apps": cachedApps
            ])
          case "applyShield":
            ScreenTimeManager.shared.applyShield()
            result(true)
          case "clearShield":
            ScreenTimeManager.shared.clearShield()
            result(true)
          case "syncShield":
            let args = call.arguments as? [String: Any]
            let shouldBlock = (args?["shouldBlock"] as? Bool) ?? true
            let breakEndTimeMs = args?["breakEndTimeMs"] as? Double
            let breakEndDate: Date? = {
              if let ms = breakEndTimeMs, ms > 0 {
                return Date(timeIntervalSince1970: ms / 1000.0)
              }
              return nil
            }()
            let rawSchedules = args?["schedules"] as? [[String: Any]]
            if let rawSchedules = rawSchedules {
              ScreenTimeManager.shared.updateSchedules(from: rawSchedules)
            }
            ScreenTimeManager.shared.syncShield(shouldBlock: shouldBlock, breakEndTime: breakEndDate)

            let sessionRemaining = args?["sessionRemaining"] as? String
            let protectedToday = args?["protectedToday"] as? String
            let screenTimeToday = args?["screenTimeToday"] as? String
            let scheduleTitle = args?["scheduleTitle"] as? String
            let projectedTimeText = args?["projectedTimeText"] as? String
            let projectedLabel = args?["projectedLabel"] as? String
            let isSavingTime = args?["isSavingTime"] as? Bool
            let baselineMinutes = args?["baselineMinutes"] as? Int
            let elapsedSavedMinutes = args?["elapsedSavedMinutes"] as? Int

            DispatchQueue.global(qos: .utility).async {
              let sharedDefaults = UserDefaults(suiteName: ScreenTimeManager.appGroupId)
              if let sessionRemaining = sessionRemaining {
                sharedDefaults?.set(sessionRemaining, forKey: "oruv_session_remaining")
              }
              if let protectedToday = protectedToday {
                sharedDefaults?.set(protectedToday, forKey: "oruv_protected_today")
              }
              if let screenTimeToday = screenTimeToday {
                sharedDefaults?.set(screenTimeToday, forKey: "oruv_screen_time_today")
              }
              if let scheduleTitle = scheduleTitle {
                sharedDefaults?.set(scheduleTitle, forKey: "oruv_schedule_title")
              }
              if let projectedTimeText = projectedTimeText {
                sharedDefaults?.set(projectedTimeText, forKey: "oruv_projected_time")
              }
              if let projectedLabel = projectedLabel {
                sharedDefaults?.set(projectedLabel, forKey: "oruv_projected_label")
              }
              if let isSavingTime = isSavingTime {
                sharedDefaults?.set(isSavingTime, forKey: "oruv_is_saving_time")
              }
              if let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ScreenTimeManager.appGroupId) {
                let metricsURL = containerURL.appendingPathComponent("insights_metrics.json")
                var metricsDict: [String: Any] = [:]
                if let baselineMinutes = baselineMinutes {
                  metricsDict["baselineMinutes"] = baselineMinutes
                }
                if let elapsedSavedMinutes = elapsedSavedMinutes {
                  metricsDict["elapsedSavedMinutes"] = elapsedSavedMinutes
                }
                if let projectedTimeText = projectedTimeText {
                  metricsDict["projectedTimeText"] = projectedTimeText
                }
                if !metricsDict.isEmpty, let data = try? JSONSerialization.data(withJSONObject: metricsDict, options: []) {
                  ScreenTimeManager.writeProtectedAppGroupData(data, to: metricsURL)
                }
              }
            }
            result(true)
          default:
            result(FlutterMethodNotImplemented)
          }
          return
        }
        #endif
        result([
          "authorized": false,
          "error": "Screen Time API requires iOS 16.0 or newer."
        ])
      }
    }
  }
