import DeviceActivity
import FamilyControls
import ManagedSettings
import SwiftUI

// The redesign's Screen time page (opened from home's card). Usage data can
// only be read and drawn inside this extension, so the body of that page is
// this view; the app's native ScreenTimeScreen (OruvShieldEngine.swift) adds
// the header and the Today / Week switch.

extension DeviceActivityReport.Context {
  static let oruvScreenTimeDetail = Self("OruvScreenTimeDetail")
}

struct OruvUsageApp: Identifiable, @unchecked Sendable {
  let id: String
  let token: ApplicationToken?
  let name: String
  let seconds: TimeInterval
  let pickups: Int
  let notifications: Int
}

struct OruvScreenTimeDetailConfiguration: @unchecked Sendable {
  /// Week view: one bucket per day for the last 7 days. Today view: one per hour.
  let isWeek: Bool
  /// Seconds per bucket, oldest first.
  let buckets: [TimeInterval]
  let bucketStarts: [Date]
  let total: TimeInterval
  let apps: [OruvUsageApp]
  /// The apps used in each bucket (hour or day), most used first. Shown
  /// when that bucket's bar is tapped.
  let bucketApps: [[OruvUsageApp]]
  let pickups: Int
  let notifications: Int
  let firstPickup: Date?
}

nonisolated struct OruvScreenTimeDetailReport: DeviceActivityReportScene {
  let context: DeviceActivityReport.Context = .oruvScreenTimeDetail
  let content: (OruvScreenTimeDetailConfiguration) -> OruvScreenTimeDetailView

  func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> OruvScreenTimeDetailConfiguration {
    let cal = Calendar.current
    let now = Date()
    let today = cal.startOfDay(for: now)

    var isWeek = false
    var byBucket: [Int: TimeInterval] = [:]
    var apps: [String: (token: ApplicationToken?, name: String, secs: TimeInterval, pickups: Int, notifs: Int)] = [:]
    var perBucket: [Int: [String: (token: ApplicationToken?, name: String, secs: TimeInterval, pickups: Int, notifs: Int)]] = [:]
    var pickups = 0
    var notifications = 0
    var firstPickup: Date?

    for await activity in data {
      for await segment in activity.activitySegments {
        let start = segment.dateInterval.start
        var bucket: Int?
        if segment.dateInterval.duration > 2 * 3600 {
          isWeek = true
          let ago = cal.dateComponents([.day], from: cal.startOfDay(for: start), to: today).day ?? 0
          guard (0..<7).contains(ago) else { continue }
          bucket = 6 - ago
          byBucket[6 - ago, default: 0] += segment.totalActivityDuration
        } else {
          guard cal.isDate(start, inSameDayAs: today) else { continue }
          bucket = cal.component(.hour, from: start)
          byBucket[bucket!, default: 0] += segment.totalActivityDuration
        }
        if let fp = segment.firstPickup, cal.isDate(fp, inSameDayAs: today) {
          firstPickup = min(firstPickup ?? fp, fp)
        }
        for await cat in segment.categories {
          for await app in cat.applications {
            let name = app.application.localizedDisplayName ?? "App"
            let key = app.application.bundleIdentifier ?? name
            var a = apps[key] ?? (app.application.token, name, 0, 0, 0)
            a.secs += app.totalActivityDuration
            a.pickups += app.numberOfPickups
            a.notifs += app.numberOfNotifications
            apps[key] = a
            if let bucket {
              var h = perBucket[bucket]?[key] ?? (app.application.token, name, 0, 0, 0)
              h.secs += app.totalActivityDuration
              h.pickups += app.numberOfPickups
              h.notifs += app.numberOfNotifications
              perBucket[bucket, default: [:]][key] = h
            }
            pickups += app.numberOfPickups
            notifications += app.numberOfNotifications
          }
        }
      }
    }

    let count = isWeek ? 7 : 24
    let starts: [Date] = (0..<count).map { i in
      isWeek
        ? cal.date(byAdding: .day, value: i - 6, to: today) ?? today
        : cal.date(byAdding: .hour, value: i, to: today) ?? today
    }
    let buckets = (0..<count).map { byBucket[$0] ?? 0 }
    let bucketApps: [[OruvUsageApp]] = (0..<count).map { b in
      (perBucket[b] ?? [:])
        .map { OruvUsageApp(id: $0.key, token: $0.value.token, name: $0.value.name,
                            seconds: $0.value.secs, pickups: $0.value.pickups, notifications: $0.value.notifs) }
        .filter { $0.seconds >= 30 }
        .sorted { $0.seconds > $1.seconds }
    }
    return OruvScreenTimeDetailConfiguration(
      isWeek: isWeek,
      buckets: buckets,
      bucketStarts: starts,
      total: buckets.reduce(0, +),
      apps: apps
        .map { OruvUsageApp(id: $0.key, token: $0.value.token, name: $0.value.name,
                            seconds: $0.value.secs, pickups: $0.value.pickups, notifications: $0.value.notifs) }
        .filter { $0.seconds >= 60 }
        .sorted { $0.seconds > $1.seconds },
      bucketApps: bucketApps,
      pickups: pickups,
      notifications: notifications,
      firstPickup: firstPickup)
  }
}

// MARK: - View

private enum Ink {
  static let ink = Color(red: 0x1B / 255, green: 0x24 / 255, blue: 0x33 / 255)
  static let soft = Color(red: 0x4E / 255, green: 0x5A / 255, blue: 0x6B / 255)
  static let muted = Color(red: 0x98 / 255, green: 0xA3 / 255, blue: 0xB3 / 255)
  static let line = Color(red: 0xED / 255, green: 0xF1 / 255, blue: 0xF6 / 255)
  static let field = Color(red: 0xF4 / 255, green: 0xF6 / 255, blue: 0xFA / 255)
  static let blue = Color(red: 0x12 / 255, green: 0x73 / 255, blue: 0xEB / 255)

  static func hex(_ v: UInt32) -> Color {
    Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
  }
  /// Same gradients as home's cards, so the page feels like part of it.
  static let skyBlue = [hex(0x6AAEFF), hex(0x3D8FF5)]   // home's Screen time card
  static let coral = [hex(0xFF7A59), hex(0xF43F5E)]     // home's Urges card
  static let amber = [hex(0xFFB547), hex(0xF59E0B)]
  static let purple = [hex(0x8B7BFF), hex(0x6D4AF0)]
}

private func gradient(_ colors: [Color]) -> LinearGradient {
  LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
}

private func rounded(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font {
  .system(size: size, weight: weight, design: .rounded)
}

private func fmt(_ seconds: TimeInterval) -> String {
  let m = Int(seconds / 60)
  if m == 0 { return seconds > 0 ? "<1m" : "0m" }
  let h = m / 60, r = m % 60
  if h == 0 { return "\(r)m" }
  return r == 0 ? "\(h)h" : "\(h)h \(r)m"
}

struct OruvScreenTimeDetailView: View {
  let configuration: OruvScreenTimeDetailConfiguration
  @State private var showAllApps = false
  /// The hour (today) or day (week) whose bar was tapped. The hero and
  /// Most used show only that bucket, and it stays picked: tapping the
  /// current hour or today's bar (or the picked bar again) goes back to the
  /// whole day or week, and so does leaving the page.
  @State private var picked: Int?

  /// The bar for now: this hour, or today in the week view.
  private var currentBucket: Int {
    c.isWeek ? c.buckets.count - 1 : Calendar.current.component(.hour, from: Date())
  }

  private func tapBucket(_ i: Int) {
    let back = i == currentBucket || i == picked
    guard back || c.buckets[i] > 0 else { return }
    withAnimation(.easeInOut(duration: 0.2)) { picked = back ? nil : i }
  }

  /// "Tuesday", or "Today" for the last day of the week.
  private func dayName(_ i: Int) -> String {
    i == c.bucketStarts.count - 1 ? "Today" : c.bucketStarts[i].formatted(.dateTime.weekday(.wide))
  }

  /// Under the hero number: "from 6 PM – 7 PM", "on Tuesday", "today".
  private func pickedSubtitle(_ i: Int) -> String {
    if !c.isWeek { return "from \(hourRange(i))" }
    return i == c.bucketStarts.count - 1 ? "today" : "on \(dayName(i))"
  }

  /// Most used's title: "Used 6 PM – 7 PM", "Used on Tuesday", "Used today".
  private func pickedTitle(_ i: Int) -> String {
    if !c.isWeek { return "Used \(hourRange(i))" }
    return i == c.bucketStarts.count - 1 ? "Used today" : "Used on \(dayName(i))"
  }

  /// "6 PM – 7 PM"
  private func hourRange(_ i: Int) -> String {
    let f = DateFormatter()
    f.dateFormat = "h a"
    let start = c.bucketStarts[i]
    let end = start.addingTimeInterval(3600)
    return "\(f.string(from: start)) – \(f.string(from: end))"
  }

  private var c: OruvScreenTimeDetailConfiguration { configuration }

  /// Days in the week view that had any use (today counts even if empty).
  private var activeDays: Int { max(1, c.buckets.dropLast().filter { $0 > 0 }.count + 1) }

  private var headline: TimeInterval { c.isWeek ? c.total / Double(activeDays) : c.total }

  private var subtitle: String {
    if c.isWeek { return "a day on average · \(fmt(c.total)) this week" }
    return "so far today"
  }

  var body: some View {
    ScrollView(showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        hero

        if c.total < 60 {
          Text(c.isWeek ? "No screen time this week yet." : "No screen time yet today.")
            .font(rounded(14, .bold))
            .foregroundColor(Ink.muted)
            .padding(.top, 24)
        } else {
          stats.padding(.top, 10)
          mostUsed.padding(.top, 26)
        }
        Spacer(minLength: 40)
      }
      .padding(.horizontal, 20)
      .padding(.top, 4)
      .frame(maxWidth: .infinity, alignment: .leading)
      // Drags must start a scroll from anywhere, not just on text or shapes.
      .contentShape(Rectangle())
    }
    // Opaque, so it covers the host's loading spinner once it's drawn.
    .background(Color.white)
  }

  // MARK: chart

  private var hero: some View {
    let top = max(c.isWeek ? 3600 : 300, c.buckets.max() ?? 1)
    let now = Calendar.current.component(.hour, from: Date())
    return VStack(alignment: .leading, spacing: 0) {
      Text(fmt(picked.map { c.buckets[$0] } ?? headline))
        .font(rounded(40))
        .foregroundColor(.white)
        .contentTransition(.numericText())
      Text(picked.map(pickedSubtitle) ?? subtitle)
        .font(rounded(14, .bold))
        .foregroundColor(.white.opacity(0.85))
        .padding(.top, -2)

      HStack(alignment: .bottom, spacing: c.isWeek ? 10 : 3) {
        ForEach(Array(c.buckets.enumerated()), id: \.offset) { i, v in
          let current = c.isWeek ? i == c.buckets.count - 1 : i == now
          // A tapped bar stands out; the rest fade back.
          let opacity: Double = picked.map { $0 == i ? 1 : 0.22 } ?? (current ? 1 : 0.42)
          RoundedRectangle(cornerRadius: c.isWeek ? 6 : 3)
            .fill(Color.white.opacity(opacity))
            .frame(height: v > 0 ? max(4, 110 * CGFloat(v / top)) : 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            // The whole column is the tap target: the bars are thin.
            .contentShape(Rectangle())
            .onTapGesture { tapBucket(i) }
        }
      }
      .frame(height: 110, alignment: .bottom)
      .padding(.top, 18)
      HStack(spacing: c.isWeek ? 10 : 3) {
        if c.isWeek {
          ForEach(Array(c.bucketStarts.enumerated()), id: \.offset) { i, d in
            Text(i == c.bucketStarts.count - 1 ? "Today" : d.formatted(.dateTime.weekday(.abbreviated)))
              .font(rounded(11, i == c.bucketStarts.count - 1 ? .black : .bold))
              .foregroundColor(.white.opacity(i == c.bucketStarts.count - 1 ? 1 : 0.8))
              .lineLimit(1)
              .minimumScaleFactor(0.7)
              .frame(maxWidth: .infinity)
          }
        } else {
          ForEach(["12 AM", "6 AM", "12 PM", "6 PM"], id: \.self) { l in
            Text(l)
              .font(rounded(11, .bold))
              .foregroundColor(.white.opacity(0.8))
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
      .padding(.top, 8)
    }
    .padding(18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      ZStack(alignment: .topTrailing) {
        RoundedRectangle(cornerRadius: 24).fill(gradient(Ink.skyBlue))
        // Big faint phone in the corner, like home's card.
        Image(systemName: "iphone")
          .font(.system(size: 92, weight: .bold))
          .foregroundColor(.white.opacity(0.16))
          .rotationEffect(.degrees(-17))
          .offset(x: 14, y: -12)
      }
      .clipShape(RoundedRectangle(cornerRadius: 24)))
  }

  // MARK: stats

  private var stats: some View {
    HStack(spacing: 10) {
      stat(c.isWeek ? "\(c.pickups / activeDays)" : "\(c.pickups)",
           c.isWeek ? "pickups a day" : "pickups", Ink.coral)
      if c.isWeek {
        let busiest = c.buckets.indices.max { c.buckets[$0] < c.buckets[$1] } ?? 0
        stat(c.bucketStarts[busiest].formatted(.dateTime.weekday(.abbreviated)), "busiest day", Ink.amber)
      } else {
        stat(c.firstPickup?.formatted(date: .omitted, time: .shortened) ?? "—", "first pickup", Ink.amber)
      }
      stat(c.isWeek ? "\(c.notifications / activeDays)" : "\(c.notifications)",
           c.isWeek ? "alerts a day" : "notifications", Ink.purple)
    }
  }

  private func stat(_ value: String, _ label: String, _ colors: [Color]) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(value)
        .font(rounded(19))
        .foregroundColor(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
      Text(label)
        .font(rounded(11.5, .bold))
        .foregroundColor(.white.opacity(0.88))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 11)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 18).fill(gradient(colors)))
  }

  // MARK: most used

  private var mostUsed: some View {
    let list = picked.map { c.bucketApps[$0] } ?? c.apps
    let shown = showAllApps || picked != nil ? list : Array(list.prefix(8))
    let top = list.first?.seconds ?? 1
    return VStack(alignment: .leading, spacing: 4) {
      sectionTitle(picked.map(pickedTitle) ?? "Most used")
      if picked != nil && list.isEmpty {
        Text("Under a minute in each app.")
          .font(rounded(14, .bold))
          .foregroundColor(Ink.muted)
          .padding(.vertical, 8)
      }
      ForEach(shown) { app in
        HStack(spacing: 12) {
          icon(app.token)
          VStack(alignment: .leading, spacing: 5) {
            HStack {
              Text(app.name)
                .font(rounded(15, .heavy))
                .foregroundColor(Ink.ink)
                .lineLimit(1)
              Spacer(minLength: 8)
              Text(fmt(app.seconds))
                .font(rounded(14, .heavy))
                .foregroundColor(Ink.ink)
            }
            bar(app.seconds / top)
            if app.pickups > 0 {
              // A whole week averages per day; one picked day or hour doesn't.
              let perDay = c.isWeek && picked == nil
              let n = perDay ? max(1, app.pickups / activeDays) : app.pickups
              Text("Opened \(n) \(n == 1 ? "time" : "times")\(perDay ? " a day" : "")")
                .font(rounded(11.5, .bold))
                .foregroundColor(Ink.muted)
            }
          }
        }
        .padding(.vertical, 8)
      }
      if picked == nil && c.apps.count > 8 {
        Button {
          withAnimation(.easeInOut(duration: 0.25)) { showAllApps.toggle() }
        } label: {
          Text(showAllApps ? "Show less" : "Show all \(c.apps.count) apps")
            .font(rounded(14, .heavy))
            .foregroundColor(Ink.blue)
            .padding(.vertical, 8)
        }
      }
    }
  }

  // MARK: bits

  private func sectionTitle(_ t: String) -> some View {
    Text(t)
      .font(rounded(17, .black))
      .foregroundColor(Ink.ink)
      .padding(.bottom, 4)
  }

  private func bar(_ fraction: Double) -> some View {
    GeometryReader { g in
      ZStack(alignment: .leading) {
        Capsule().fill(Ink.line)
        Capsule()
          .fill(LinearGradient(colors: Ink.skyBlue, startPoint: .leading, endPoint: .trailing))
          .frame(width: max(6, g.size.width * CGFloat(min(1, fraction))))
      }
    }
    .frame(height: 6)
  }

  @ViewBuilder
  private func icon(_ token: ApplicationToken?) -> some View {
    Group {
      if let token {
        Label(token).labelStyle(.iconOnly)
      } else {
        Image(systemName: "app.fill").foregroundColor(Ink.muted)
      }
    }
    // Label icons draw at a fixed ~30pt; scale them to the tile.
    .scaleEffect(38 / 30)
    .frame(width: 38, height: 38)
  }
}
