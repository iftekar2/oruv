import DeviceActivity
import FamilyControls
import ManagedSettings
import SwiftUI

// The redesign's Screen time page (opened from home's card). Usage data can
// only be read and drawn inside this extension, so the whole body of that
// page is this view; Flutter adds the header and the Today / Week switch
// (see OruvShieldEngine's `oruv/screen_time_detail`).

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

struct OruvUsageCategory: Identifiable, @unchecked Sendable {
  let id: String
  let token: ActivityCategoryToken?
  let name: String
  let seconds: TimeInterval
}

struct OruvScreenTimeDetailConfiguration: @unchecked Sendable {
  /// Week view: one bucket per day for the last 7 days. Today view: one per hour.
  let isWeek: Bool
  /// Seconds per bucket, oldest first.
  let buckets: [TimeInterval]
  let bucketStarts: [Date]
  let total: TimeInterval
  let apps: [OruvUsageApp]
  let categories: [OruvUsageCategory]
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
    var cats: [String: (token: ActivityCategoryToken?, name: String, secs: TimeInterval)] = [:]
    var pickups = 0
    var notifications = 0
    var firstPickup: Date?

    for await activity in data {
      for await segment in activity.activitySegments {
        let start = segment.dateInterval.start
        if segment.dateInterval.duration > 2 * 3600 {
          isWeek = true
          let ago = cal.dateComponents([.day], from: cal.startOfDay(for: start), to: today).day ?? 0
          guard (0..<7).contains(ago) else { continue }
          byBucket[6 - ago, default: 0] += segment.totalActivityDuration
        } else {
          guard cal.isDate(start, inSameDayAs: today) else { continue }
          byBucket[cal.component(.hour, from: start), default: 0] += segment.totalActivityDuration
        }
        if let fp = segment.firstPickup, cal.isDate(fp, inSameDayAs: today) {
          firstPickup = min(firstPickup ?? fp, fp)
        }
        for await cat in segment.categories {
          let cName = cat.category.localizedDisplayName ?? "Other"
          let cKey = cat.category.token.map { "\($0.hashValue)" } ?? cName
          var c = cats[cKey] ?? (cat.category.token, cName, 0)
          c.secs += cat.totalActivityDuration
          cats[cKey] = c
          for await app in cat.applications {
            let name = app.application.localizedDisplayName ?? "App"
            let key = app.application.bundleIdentifier ?? name
            var a = apps[key] ?? (app.application.token, name, 0, 0, 0)
            a.secs += app.totalActivityDuration
            a.pickups += app.numberOfPickups
            a.notifs += app.numberOfNotifications
            apps[key] = a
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
      categories: cats
        .map { OruvUsageCategory(id: $0.key, token: $0.value.token, name: $0.value.name, seconds: $0.value.secs) }
        .filter { $0.seconds >= 60 }
        .sorted { $0.seconds > $1.seconds },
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
}

private func rounded(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font {
  .system(size: size, weight: weight, design: .rounded)
}

private func fmt(_ seconds: TimeInterval) -> String {
  let m = Int(seconds / 60)
  let h = m / 60, r = m % 60
  if h == 0 { return "\(r)m" }
  return r == 0 ? "\(h)h" : "\(h)h \(r)m"
}

struct OruvScreenTimeDetailView: View {
  let configuration: OruvScreenTimeDetailConfiguration
  @State private var showAllApps = false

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
        Text(fmt(headline))
          .font(rounded(40))
          .foregroundColor(Ink.ink)
        Text(subtitle)
          .font(rounded(14, .bold))
          .foregroundColor(Ink.muted)
          .padding(.top, -2)

        chart.padding(.top, 18)

        if c.total < 60 {
          Text(c.isWeek ? "No screen time this week yet." : "No screen time yet today.")
            .font(rounded(14, .bold))
            .foregroundColor(Ink.muted)
            .padding(.top, 24)
        } else {
          stats.padding(.top, 12)
          insights.padding(.top, 26)
          mostUsed.padding(.top, 26)
          if c.categories.count > 1 { categories.padding(.top, 26) }
        }
        Spacer(minLength: 40)
      }
      .padding(.horizontal, 20)
      .padding(.top, 4)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .background(Color.clear)
  }

  // MARK: chart

  private var chart: some View {
    let top = max(c.isWeek ? 3600 : 300, c.buckets.max() ?? 1)
    let now = Calendar.current.component(.hour, from: Date())
    return VStack(spacing: 8) {
      HStack(alignment: .bottom, spacing: c.isWeek ? 10 : 3) {
        ForEach(Array(c.buckets.enumerated()), id: \.offset) { i, v in
          let current = c.isWeek ? i == c.buckets.count - 1 : i == now
          RoundedRectangle(cornerRadius: c.isWeek ? 6 : 3)
            .fill(current ? Ink.blue : Ink.blue.opacity(0.28))
            .frame(height: v > 0 ? max(4, 120 * CGFloat(v / top)) : 3)
            .frame(maxWidth: .infinity)
        }
      }
      .frame(height: 120, alignment: .bottom)
      HStack(spacing: c.isWeek ? 10 : 3) {
        if c.isWeek {
          ForEach(Array(c.bucketStarts.enumerated()), id: \.offset) { i, d in
            Text(i == c.bucketStarts.count - 1 ? "Today" : d.formatted(.dateTime.weekday(.abbreviated)))
              .font(rounded(11, .bold))
              .foregroundColor(i == c.bucketStarts.count - 1 ? Ink.ink : Ink.muted)
              .lineLimit(1)
              .minimumScaleFactor(0.7)
              .frame(maxWidth: .infinity)
          }
        } else {
          ForEach(["12 AM", "6 AM", "12 PM", "6 PM"], id: \.self) { l in
            Text(l)
              .font(rounded(11, .bold))
              .foregroundColor(Ink.muted)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
    }
    .padding(16)
    .background(RoundedRectangle(cornerRadius: 22).fill(Ink.field))
  }

  // MARK: stats

  private var stats: some View {
    HStack(spacing: 10) {
      stat(c.isWeek ? "\(c.pickups / activeDays)" : "\(c.pickups)",
           c.isWeek ? "pickups a day" : "pickups")
      if c.isWeek {
        let busiest = c.buckets.indices.max { c.buckets[$0] < c.buckets[$1] } ?? 0
        stat(c.bucketStarts[busiest].formatted(.dateTime.weekday(.abbreviated)), "busiest day")
      } else {
        stat(c.firstPickup?.formatted(date: .omitted, time: .shortened) ?? "—", "first pickup")
      }
      stat(c.isWeek ? "\(c.notifications / activeDays)" : "\(c.notifications)",
           c.isWeek ? "alerts a day" : "notifications")
    }
  }

  private func stat(_ value: String, _ label: String) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(value)
        .font(rounded(19))
        .foregroundColor(Ink.ink)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
      Text(label)
        .font(rounded(11.5, .bold))
        .foregroundColor(Ink.muted)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 11)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 16).fill(Ink.field))
  }

  // MARK: insights

  private var insightLines: [(String, String)] {
    var out: [(String, String)] = []
    if let top = c.apps.first, c.total > 0 {
      let pct = Int((top.seconds / c.total * 100).rounded())
      out.append(("chart.pie", "\(top.name) took \(pct)% of your screen time."))
    }
    if let i = c.buckets.indices.max(by: { c.buckets[$0] < c.buckets[$1] }), c.buckets[i] >= 60 {
      if c.isWeek {
        let day = c.bucketStarts[i].formatted(.dateTime.weekday(.wide))
        out.append(("calendar", "\(i == 6 ? "Today" : day) was your heaviest day, at \(fmt(c.buckets[i]))."))
      } else {
        let h = c.bucketStarts[i].formatted(.dateTime.hour())
        out.append(("clock", "Your busiest hour was \(h), with \(fmt(c.buckets[i])) on screen."))
      }
    }
    if let opened = c.apps.max(by: { $0.pickups < $1.pickups }), opened.pickups >= 5 {
      let n = c.isWeek ? opened.pickups / activeDays : opened.pickups
      out.append(("hand.tap", "You opened \(opened.name) \(n) times\(c.isWeek ? " a day" : "")."))
    }
    return out
  }

  private var insights: some View {
    VStack(alignment: .leading, spacing: 10) {
      sectionTitle("What stands out")
      ForEach(Array(insightLines.enumerated()), id: \.offset) { _, line in
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Image(systemName: line.0)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(Ink.soft)
            .frame(width: 18)
          Text(line.1)
            .font(rounded(14.5, .bold))
            .foregroundColor(Ink.ink)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  // MARK: most used

  private var mostUsed: some View {
    let shown = showAllApps ? c.apps : Array(c.apps.prefix(8))
    let top = c.apps.first?.seconds ?? 1
    return VStack(alignment: .leading, spacing: 4) {
      sectionTitle("Most used")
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
              let n = c.isWeek ? max(1, app.pickups / activeDays) : app.pickups
              Text("Opened \(n) \(n == 1 ? "time" : "times")\(c.isWeek ? " a day" : "")")
                .font(rounded(11.5, .bold))
                .foregroundColor(Ink.muted)
            }
          }
        }
        .padding(.vertical, 8)
      }
      if c.apps.count > 8 {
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

  // MARK: categories

  private var categories: some View {
    let top = c.categories.first?.seconds ?? 1
    return VStack(alignment: .leading, spacing: 4) {
      sectionTitle("By category")
      ForEach(c.categories) { cat in
        VStack(alignment: .leading, spacing: 5) {
          HStack {
            Text(cat.name)
              .font(rounded(14.5, .heavy))
              .foregroundColor(Ink.ink)
              .lineLimit(1)
            Spacer(minLength: 8)
            Text(fmt(cat.seconds))
              .font(rounded(14, .heavy))
              .foregroundColor(Ink.ink)
          }
          bar(cat.seconds / top)
        }
        .padding(.vertical, 7)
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
        Capsule().fill(Ink.blue).frame(width: max(6, g.size.width * CGFloat(min(1, fraction))))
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
