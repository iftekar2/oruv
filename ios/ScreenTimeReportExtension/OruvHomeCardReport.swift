import DeviceActivity
import SwiftUI

// The redesign's home "Screen time" card. iOS never lets usage data leave
// this extension, so the number and the week bars are drawn here and shown
// inside the Flutter card (see OruvShieldEngine's `oruv/screen_time_card`).

extension DeviceActivityReport.Context {
  static let oruvHomeCard = Self("OruvHomeCard")
}

struct OruvHomeCardConfiguration: Sendable {
  /// Minutes per day, oldest first; the last one is today.
  let days: [Int]

  var today: Int { days.last ?? 0 }

  /// Average of the earlier days that had any use.
  var usual: Int {
    let past = days.dropLast().filter { $0 > 0 }
    return past.isEmpty ? 0 : past.reduce(0, +) / past.count
  }
}

nonisolated struct OruvHomeCardReport: DeviceActivityReportScene {
  let context: DeviceActivityReport.Context = .oruvHomeCard
  let content: (OruvHomeCardConfiguration) -> OruvHomeCardView

  func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> OruvHomeCardConfiguration {
    let cal = Calendar.current
    let today = cal.startOfDay(for: Date())
    var byDay: [Int: TimeInterval] = [:]  // days ago -> seconds
    for await activity in data {
      for await segment in activity.activitySegments {
        let day = cal.startOfDay(for: segment.dateInterval.start)
        let ago = cal.dateComponents([.day], from: day, to: today).day ?? 0
        guard (0..<7).contains(ago) else { continue }
        byDay[ago, default: 0] += segment.totalActivityDuration
      }
    }
    return OruvHomeCardConfiguration(days: (0..<7).reversed().map { Int((byDay[$0] ?? 0) / 60) })
  }
}

struct OruvHomeCardView: View {
  let configuration: OruvHomeCardConfiguration

  private func fmt(_ m: Int) -> String {
    let h = m / 60, r = m % 60
    if h == 0 { return "\(r)m" }
    return r == 0 ? "\(h)h" : "\(h)h \(r)m"
  }

  private var caption: String {
    let c = configuration
    guard c.usual > 0, c.today > 0 else { return "so far today" }
    let diff = Int((1 - Double(c.today) / Double(c.usual)) * 100)
    if diff > 0 { return "↓ \(diff)% vs usual" }
    return "so far today"
  }

  var body: some View {
    let days = configuration.days
    let top = max(1, days.max() ?? 1)
    VStack(alignment: .leading, spacing: 2) {
      Text(fmt(configuration.today))
        .font(.system(size: 28, weight: .heavy, design: .rounded))
        .foregroundColor(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Text(caption)
        .font(.system(size: 12, weight: .bold, design: .rounded))
        .foregroundColor(.white.opacity(0.9))
      Spacer(minLength: 8)
      HStack(alignment: .bottom, spacing: 4) {
        ForEach(Array(days.enumerated()), id: \.offset) { i, m in
          RoundedRectangle(cornerRadius: 3)
            .fill(Color.white.opacity(i == days.count - 1 ? 1 : 0.4))
            .frame(height: max(3, 30 * CGFloat(m) / CGFloat(top)))
            .frame(maxWidth: .infinity)
        }
      }
      .frame(height: 30, alignment: .bottom)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.clear)
  }
}
