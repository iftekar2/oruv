import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Oru's shield screen. Shows which shield is on and until when, in that
/// shield's color. This extension may only read the app group.
class ShieldConfigurationExtension: ShieldConfigurationDataSource {
  private let ink = UIColor(red: 0.106, green: 0.141, blue: 0.2, alpha: 1)  // #1B2433
  private let inkSoft = UIColor(red: 0.306, green: 0.353, blue: 0.42, alpha: 1)  // #4E5A6B

  /// Oru, drawn by the app and bundled here. Changes mood as urges add up.
  private func oru(_ name: String) -> UIImage? {
    let bundle = Bundle(for: ShieldConfigurationExtension.self)
    return UIImage(named: name, in: bundle, compatibleWith: nil)
      ?? UIImage(named: "AppLogo", in: bundle, compatibleWith: nil)
  }

  private static let lines = [
    "Take a breath. You’ve got this.",
    "Your future self says thanks.",
    "Stay with it. This is the good part.",
    "Look up. Something real is nearby.",
    "Every skip is a small win.",
    "The feed will wait. Your focus won’t.",
  ]

  /// Rough perceived brightness, to keep text readable on light colors.
  private func isLight(_ c: UIColor) -> Bool {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    c.getRed(&r, green: &g, blue: &b, alpha: &a)
    return 0.299 * r + 0.587 * g + 0.114 * b > 0.68
  }

  private func color(_ argb: UInt32) -> UIColor {
    UIColor(
      red: CGFloat((argb >> 16) & 0xFF) / 255,
      green: CGFloat((argb >> 8) & 0xFF) / 255,
      blue: CGFloat(argb & 0xFF) / 255,
      alpha: 1)
  }

  private func time(_ d: Date) -> String {
    let f = DateFormatter()
    f.timeStyle = .short
    f.dateStyle = .none
    return f.string(from: d)
  }

  /// When the shield blocking this app will lift, if we know.
  private func until(for shield: OruvCore.ShieldSpec?) -> Date? {
    let now = Date()
    if let s = OruvCore.loadRuntime().session, now < s.end, s.shieldId == shield?.id { return s.end }
    guard let sh = shield, sh.isScheduled, let e = sh.endMinute else { return nil }
    let cal = Calendar.current
    var end = cal.date(bySettingHour: e / 60, minute: e % 60, second: 0, of: now) ?? now
    if end <= now { end = cal.date(byAdding: .day, value: 1, to: end) ?? end }
    return end
  }

  private func make(name: String, token: ApplicationToken?) -> ShieldConfiguration {
    let shield = OruvCore.shieldBlocking(app: token)
    // Always Oru blue, whichever shield is on: the look picked in testing.
    // A brighter blue than #1273EB, because iOS darkens it with the
    // material below.
    let tint = UIColor(red: 0.18, green: 0.545, blue: 1, alpha: 1)  // #2E8BFF
    let navy = UIColor(red: 0.043, green: 0.106, blue: 0.2, alpha: 1)  // #0B1B33
    let light = isLight(tint)
    let fg: UIColor = light ? ink : .white
    let soft: UIColor = light ? inkSoft : UIColor.white.withAlphaComponent(0.86)

    // This visit is one more than the urges already logged today.
    let held = OruvCore.urgesToday()
    let mood = held == 0 ? "OruGuard" : (held < 3 ? "OruCalm" : "OruWow")

    // iOS lays this screen out itself; keep each line's last words
    // together so nothing ends on a lonely word like "nearby." or "AM."
    func keep(_ line: String) -> String {
      var parts = line.components(separatedBy: " ")
      guard parts.count > 2 else { return line }
      let tail = parts.suffix(2).joined(separator: "\u{00A0}")
      parts.removeLast(2)
      return (parts + [tail]).joined(separator: " ")
    }
    func clock(_ d: Date) -> String {
      time(d).replacingOccurrences(of: " ", with: "\u{00A0}").replacingOccurrences(of: "\u{202F}", with: "\u{00A0}")
    }

    let detox = OruvCore.lockedByDetox(app: token)
    let title = detox ? "Social time’s up" : (shield.map { "\($0.name) is on" } ?? "Oru is on guard")
    var lines = [Self.lines[held % Self.lines.count]]
    if let line = OruvCore.challengeLine(for: shield) { lines.append(line) }
    if detox {
      lines.append("You’ve had your 30 minutes today. \(name) opens again at\u{00A0}midnight.")
    } else if let u = until(for: shield) {
      lines.append("\(name) opens again at\u{00A0}\(clock(u)).")
    } else {
      lines.append("\(name) is locked for now.")
    }
    if held > 0 {
      lines.append(held == 1 ? "You’ve held off once today." : "You’ve held off \(held) times today.")
    }

    let offerPass = !detox && OruvCore.canOfferPass()
    return ShieldConfiguration(
      // iOS always lays a material over this color. With none set it picks a
      // heavy one (navy in dark mode); the light ones wash blue out to pale.
      // The thinnest dark one keeps a real blue.
      backgroundBlurStyle: .systemUltraThinMaterialDark,
      backgroundColor: tint,
      icon: oru(mood),
      title: .init(text: title, color: fg),
      // The leading line break puts a little air under the title.
      subtitle: .init(text: "\n" + lines.map(keep).joined(separator: "\n\n"), color: soft),
      // iOS lightens colored button text, so the label stays white (the one
      // color it shows true) on a navy button.
      primaryButtonLabel: .init(text: "Back to focus", color: .white),
      primaryButtonBackgroundColor: navy,
      secondaryButtonLabel: offerPass ? .init(text: "Open for 1 minute", color: soft) : nil
    )
  }

  override func configuration(shielding application: Application) -> ShieldConfiguration {
    make(name: application.localizedDisplayName ?? "This app", token: application.token)
  }

  override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
    make(name: application.localizedDisplayName ?? "This app", token: application.token)
  }

  override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
    make(name: webDomain.domain ?? "This website", token: nil)
  }

  override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
    make(name: webDomain.domain ?? "This website", token: nil)
  }
}
