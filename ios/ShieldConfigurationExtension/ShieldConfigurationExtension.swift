import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Oru's shield screen. Shows which shield is on and until when, in that
/// shield's color. This extension may only read the app group.
class ShieldConfigurationExtension: ShieldConfigurationDataSource {
  private let ink = UIColor(red: 0.106, green: 0.141, blue: 0.2, alpha: 1)  // #1B2433
  private let inkSoft = UIColor(red: 0.306, green: 0.353, blue: 0.42, alpha: 1)  // #4E5A6B

  private var logo: UIImage? {
    let bundle = Bundle(for: ShieldConfigurationExtension.self)
    guard let source = UIImage(named: "AppLogo", in: bundle, compatibleWith: nil) else {
      return UIImage(systemName: "shield.fill")
    }
    let size = source.size
    return UIGraphicsImageRenderer(size: size).image { _ in
      let rect = CGRect(origin: .zero, size: size)
      UIBezierPath(roundedRect: rect, cornerRadius: min(size.width, size.height) * 0.22).addClip()
      source.draw(in: rect)
    }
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
    let tint = shield.map { color($0.color) } ?? UIColor(red: 0.071, green: 0.451, blue: 0.922, alpha: 1)
    let title = shield.map { "\($0.name) is on" } ?? "Oru is guarding this"
    var subtitle = "\(name) is locked"
    if let u = until(for: shield) { subtitle += " until \(time(u))" }
    subtitle += ".\nTake a breath. You’ve got this."

    let offerPass = OruvCore.canOfferPass()
    return ShieldConfiguration(
      backgroundBlurStyle: .systemUltraThinMaterialLight,
      backgroundColor: .white,
      icon: logo,
      title: .init(text: title, color: ink),
      subtitle: .init(text: subtitle, color: inkSoft),
      primaryButtonLabel: .init(text: "Close app", color: .white),
      primaryButtonBackgroundColor: tint,
      secondaryButtonLabel: offerPass ? .init(text: "Open for 1 minute", color: inkSoft) : nil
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
