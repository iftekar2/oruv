// OruvHome.swift
//
// Home, drawn natively. Flutter owns the app's state and every sheet and
// page; it sends home a snapshot over the `oruv/home` channel
// (lib/redesign/native/native_home.dart) and gets back what was tapped.
//
// Why: home needs real app icons and the Screen Time report, which only
// Apple's own views can draw. Embedded in a Flutter page as platform views
// they made home lag (Flutter has to line up every frame with UIKit). Here
// they are ordinary SwiftUI views, and the Flutter view sits on top,
// transparent, until a sheet or page opens over home.

import Flutter
import SwiftUI
import UIKit

// MARK: - Root: native home underneath, Flutter on top

final class OruvRootViewController: UIViewController {
  let flutter: FlutterViewController

  init(flutter: FlutterViewController) {
    self.flutter = flutter
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .white

    #if canImport(FamilyControls)
    if #available(iOS 16.0, *) {
      let home = UIHostingController(rootView: OruvHomeRoot(model: OruvHomeModel.shared))
      home.view.backgroundColor = .white
      addChild(home)
      home.view.frame = view.bounds
      home.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      view.addSubview(home.view)
      home.didMove(toParent: self)
      OruvHomeModel.shared.onHomeActive = { [weak self] active in
        // While home is in front, touches pass through Flutter to it.
        self?.flutter.view.isUserInteractionEnabled = !active
      }
    }
    #endif

    flutter.isViewOpaque = false
    flutter.view.backgroundColor = .clear
    addChild(flutter)
    flutter.view.frame = view.bounds
    flutter.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(flutter.view)
    flutter.didMove(toParent: self)
  }

  override var childForStatusBarStyle: UIViewController? { flutter }
  override var childForStatusBarHidden: UIViewController? { flutter }
  override var childForHomeIndicatorAutoHidden: UIViewController? { flutter }
  override var supportedInterfaceOrientations: UIInterfaceOrientationMask { flutter.supportedInterfaceOrientations }
}

#if canImport(FamilyControls)

// MARK: - Snapshot (mirrors NativeHome._snapshot in Dart)

struct HomeApp: Decodable, Identifiable, Equatable {
  let id: String
  let name: String
  let token: String?
  let cat: Bool
  let color: Int
}

struct HomeSnap: Decodable, Equatable {
  struct Status: Decodable, Equatable { let label: String; let color: Int; let pulse: Bool; let tappable: Bool }
  struct Headline: Decodable, Equatable {
    let mode: String
    let endMs: Double?
    let color: Int?
    let sub: String?
    let minutes: Int?
  }
  struct Stage: Decodable, Equatable {
    let guarding: Bool
    let onBreak: Bool
    let color: Int
    let pose: String
    let face: String
    let fill: Double
    let ringStartMs: Double?
    let ringEndMs: Double?
    let apps: [HomeApp]
  }
  struct Action: Decodable, Equatable {
    let mode: String
    let label: String?
    let color: Int?
    let strict: Bool?
    let breakMinutes: Int?
  }
  struct Total: Decodable, Equatable {
    let name: String
    let color: Int
    let minutes: Int
    let live: Bool
    let when: [String]
    let share: Double
  }
  struct TopApp: Decodable, Equatable {
    let id: String
    let name: String
    let token: String?
    let cat: Bool
    let color: Int
    let count: Int
    var app: HomeApp { HomeApp(id: id, name: name, token: token, cat: cat, color: color) }
  }
  struct Urges: Decodable, Equatable { let count: Int; let top: TopApp? }
  struct ShieldItem: Decodable, Equatable, Identifiable {
    let id: String
    let name: String
    let time: String
    let days: String
    let color: Int
    let on: Bool
    let running: Bool
    let empty: Bool
    let pose: String
    let face: String
    let apps: [HomeApp]
    let extra: Int
  }
  struct ChallengeItem: Decodable, Equatable, Identifiable {
    let id: String
    let title: String
    let tagline: String
    let color: Int
    let pose: String
    let face: String
    let started: Bool
    let finished: Bool
    let day: Int
    let days: [Bool]
  }

  let streak: Int
  let status: Status
  let headline: Headline
  let stage: Stage
  let action: Action
  let goal: Int
  let focused: Int
  let progress: Double
  let totals: [Total]
  let urges: Urges
  let screenTimeAllowed: Bool
  let shields: [ShieldItem]
  let shieldsOn: Int
  let challenges: [ChallengeItem]
  let challengesActive: Int
}

// MARK: - Model

/// A value easing from one number to another over time, read per frame.
struct Glide {
  var from: Double
  var to: Double
  var at: Date = .distantPast
  var duration: Double

  func progress(_ now: Date) -> Double {
    duration <= 0 ? 1 : min(1, max(0, now.timeIntervalSince(at) / duration))
  }
  func value(_ now: Date, _ curve: (Double) -> Double) -> Double {
    from + (to - from) * curve(progress(now))
  }
}

@available(iOS 16.0, *)
final class OruvHomeModel: ObservableObject {
  static let shared = OruvHomeModel()

  @Published private(set) var snap: HomeSnap?
  @Published private(set) var front = true
  /// Cards already revealed, so scrolling back doesn't replay their entrance.
  var revealed = Set<String>()

  // Stage motion, driven by snapshot changes and read per frame.
  private(set) var on = Glide(from: 0, to: 0, duration: 1.1)
  private(set) var fill = Glide(from: 0, to: 0, duration: 1.5)
  var sloshAt: Date = .distantPast

  var onHomeActive: ((Bool) -> Void)?
  private var channel: FlutterMethodChannel?

  func attach(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "oruv/home", binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(nil); return }
      switch call.method {
      case "update":
        if let json = call.arguments as? String, let data = json.data(using: .utf8),
           let s = try? JSONDecoder().decode(HomeSnap.self, from: data) {
          self.apply(s)
        }
        result(nil)
      case "front":
        self.front = call.arguments as? Bool ?? true
        self.homeActiveChanged()
        result(nil)
      case "hide":
        self.snap = nil
        self.revealed = []
        self.homeActiveChanged()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    channel = ch
  }

  private func homeActiveChanged() {
    onHomeActive?(snap != nil && front)
  }

  private func apply(_ s: HomeSnap) {
    let now = Date()
    let first = snap == nil
    if first {
      on = Glide(from: s.stage.guarding ? 1 : 0, to: s.stage.guarding ? 1 : 0, duration: 1.1)
      fill = Glide(from: 0, to: s.stage.fill, at: now, duration: 1.5)
    } else if let old = snap {
      if old.stage.guarding != s.stage.guarding {
        let cur = on.value(now, { $0 })
        if s.stage.guarding {
          on = Glide(from: 0, to: 1, at: now, duration: 1.1)
          UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        } else {
          on = Glide(from: cur, to: 0, at: now, duration: 0.6 * cur)
        }
        sloshAt = now
      }
      if abs(fill.to - s.stage.fill) > 0.0001 {
        fill = Glide(from: fill.value(now, Ease.outCubic), to: s.stage.fill, at: now, duration: 1.5)
      }
    }
    if snap != s { snap = s }
    if first { homeActiveChanged() }
  }

  /// Dome / orbit value 0..1 and the dome's scale curve.
  func onValues(_ now: Date) -> (a: Double, dome: Double) {
    let a = on.value(now, { $0 })
    let dome = on.to < on.from ? Ease.inQuad(a) : Ease.elasticOut(a)
    return (a, dome)
  }

  func send(_ name: String, _ args: [String: Any] = [:], haptic: Bool = true) {
    if haptic { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    channel?.invokeMethod("action", arguments: ["name": name, "args": args])
  }
}

// MARK: - Look

enum Ease {
  static func outCubic(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
  static func outQuad(_ t: Double) -> Double { 1 - (1 - t) * (1 - t) }
  static func inQuad(_ t: Double) -> Double { t * t }
  static func elasticOut(_ t: Double) -> Double {
    if t <= 0 { return 0 }
    if t >= 1 { return 1 }
    let p = 0.4
    return pow(2, -10 * t) * sin((t - p / 4) * 2 * .pi / p) + 1
  }
  static func inOutBack(_ t: Double) -> Double {
    let c2 = 1.70158 * 1.525
    if t < 0.5 { return pow(2 * t, 2) * ((c2 + 1) * 2 * t - c2) / 2 }
    return (pow(2 * t - 2, 2) * ((c2 + 1) * (t * 2 - 2) + c2) + 2) / 2
  }
}

enum OC {
  static let ink = Color(argb: 0xFF1B2433)
  static let inkSoft = Color(argb: 0xFF4E5A6B)
  static let muted = Color(argb: 0xFF98A3B3)
  static let field = Color(argb: 0xFFF4F6FA)
  static let blue = Color(argb: 0xFF1273EB)
  static let green = Color(argb: 0xFF16A34A)
  static let brown = Color(argb: 0xFF9A6644)
}

/// The app's type is Nunito; SF Rounded is the closest built-in face.
func oFont(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font {
  .system(size: size, weight: weight, design: .rounded)
}

func fmtMin(_ minutes: Int) -> String {
  if minutes < 60 { return "\(minutes)m" }
  let h = minutes / 60, r = minutes % 60
  return r == 0 ? "\(h)h" : "\(h)h \(String(format: "%02d", r))m"
}

func fmtClock(_ sec: Int) -> String {
  let h = sec / 3600, m = (sec % 3600) / 60, s = sec % 60
  return h > 0 ? "\(h):\(String(format: "%02d:%02d", m, s))" : String(format: "%02d:%02d", m, s)
}

struct PressStyle: ButtonStyle {
  var scale: CGFloat = 0.93
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? scale : 1)
      .animation(configuration.isPressed ? .easeOut(duration: 0.09) : .spring(response: 0.42, dampingFraction: 0.5),
                 value: configuration.isPressed)
  }
}

/// A clock for small looping animations; stops while home is covered.
@available(iOS 16.0, *)
struct Looping<Content: View>: View {
  @EnvironmentObject var model: OruvHomeModel
  var fps: Double = 30
  @ViewBuilder let content: (Double) -> Content

  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / fps, paused: !model.front)) { tl in
      content(tl.date.timeIntervalSinceReferenceDate)
    }
  }
}

// MARK: - Oru (port of mascot.dart)

enum MascotPose: String { case idle, coffee, laptop, envelope, idea, cheer, phone }
enum MascotFace: String { case happy, sleepy, dizzy, wow }

struct FillLayer { let color: Color; let amount: Double }

@available(iOS 16.0, *)
struct MascotPainter {
  var pose: MascotPose
  var face: MascotFace
  var silhouette = false
  var layers: [FillLayer] = []
  var fill: Double = 0
  var slosh: Double = 0
  var highlight: Int? = nil

  static let vw = 200.0, vh = 230.0
  static let fillBottom = 213.0, fillTop = 24.0

  private static let body = Color(argb: 0xFF1273EB)
  private static let arm = Color(argb: 0xFF0D63DD)
  private static let legLight = Color(argb: 0xFF3A90F7)
  private static let legDark = Color(argb: 0xFF0E5FD6)
  private static let ink = Color(argb: 0xFF0B1B33)
  private static let sil = Color(argb: 0xFFE6EBF2)
  private static let silFace = Color(argb: 0xFFC6D0DD)

  private static let bodyCircles: [(Double, Double, Double)] = [
    (100, 62, 36), (69, 74, 31), (132, 70, 31), (55, 104, 29), (146, 101, 29),
    (74, 130, 29), (126, 129, 29), (100, 100, 44), (100, 136, 26),
  ]

  func paint(_ base: GraphicsContext, _ size: CGSize, _ t: Double) {
    var ctx = base
    let s = min(size.width / Self.vw, size.height / Self.vh)
    ctx.translateBy(x: (size.width - Self.vw * s) / 2, y: (size.height - Self.vh * s) / 2)
    ctx.scaleBy(x: s, y: s)
    let bob = sin(t * 2.2) * 2.2
    let wig = sin(t * 3.1) * 0.13
    let blink = Self.blink(t)
    if silhouette {
      ctx.drawLayer { layer in
        figure(layer, bob, wig, sil: true, t)
        fillLayers(layer, t)
      }
      let fy = Self.fillBottom - total * (Self.fillBottom - Self.fillTop)
      drawFace(ctx, bob, blink, fy < 82 ? Self.ink.opacity(0.8) : Self.silFace)
    } else {
      figure(ctx, bob, wig, sil: false, t)
      drawFace(ctx, bob, blink, Self.ink)
    }
  }

  var total: Double {
    if layers.isEmpty { return min(1, max(0, fill)) }
    let sum = layers.reduce(0) { $0 + $1.amount }
    return min(1, max(0, min(fill, sum)))
  }

  static func blink(_ t: Double) -> Double {
    let period = 4.1
    let p = t.truncatingRemainder(dividingBy: period)
    if p < 0.16 { return sin(p / 0.16 * .pi) }
    if Int(t / period) % 3 == 0 && p > 0.3 && p < 0.46 { return sin((p - 0.3) / 0.16 * .pi) }
    return 0
  }

  private func c(_ color: Color, _ sil: Bool) -> GraphicsContext.Shading { .color(sil ? Self.sil : color) }

  private func circle(_ ctx: GraphicsContext, _ x: Double, _ y: Double, _ r: Double, _ shading: GraphicsContext.Shading) {
    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: shading)
  }

  private func rrect(_ ctx: GraphicsContext, _ l: Double, _ t: Double, _ r: Double, _ b: Double, _ radius: Double,
                     _ shading: GraphicsContext.Shading) {
    ctx.fill(Path(roundedRect: CGRect(x: l, y: t, width: r - l, height: b - t), cornerRadius: radius), with: shading)
  }

  private func figure(_ base: GraphicsContext, _ bob: Double, _ wig: Double, sil: Bool, _ t: Double) {
    // Legs stay planted; everything above them breathes.
    rrect(base, 72, 135, 101, 205, 10, c(Self.legLight, sil))
    rrect(base, 63, 194, 101, 213, 9, c(Self.legLight, sil))
    rrect(base, 100, 135, 129, 205, 10, c(Self.legDark, sil))
    rrect(base, 99, 194, 137, 213, 9, c(Self.legDark, sil))

    var ctx = base
    ctx.translateBy(x: 0, y: bob)
    for a in sideArms(sil) { arm(ctx, a.0, a.1, sil) }
    for b in Self.bodyCircles { circle(ctx, b.0, b.1, b.2, c(Self.body, sil)) }
    antenna(ctx, wig, sil)
    if !sil || pose == .cheer { prop(ctx, sil, t) }
  }

  private func sideArms(_ sil: Bool) -> [(CGPoint, CGPoint)] {
    let lDown = (CGPoint(x: 52, y: 112), CGPoint(x: 27, y: 160))
    let rDown = (CGPoint(x: 148, y: 112), CGPoint(x: 173, y: 160))
    if sil && pose != .cheer { return [lDown, rDown] }
    switch pose {
    case .idle: return [lDown, rDown]
    case .coffee, .phone: return [lDown]
    case .laptop, .envelope: return [rDown]
    case .idea: return []
    case .cheer: return [(CGPoint(x: 56, y: 100), CGPoint(x: 22, y: 56)), (CGPoint(x: 144, y: 100), CGPoint(x: 178, y: 56))]
    }
  }

  private func arm(_ ctx: GraphicsContext, _ from: CGPoint, _ to: CGPoint, _ sil: Bool) {
    var p = Path()
    p.move(to: from)
    p.addLine(to: to)
    ctx.stroke(p, with: c(Self.arm, sil), style: StrokeStyle(lineWidth: 13, lineCap: .round))
    let dx = to.x - from.x, dy = to.y - from.y
    let d = max(0.001, (dx * dx + dy * dy).squareRoot())
    hand(ctx, to, CGPoint(x: dx / d, y: dy / d), sil)
  }

  private func hand(_ ctx: GraphicsContext, _ at: CGPoint, _ dir: CGPoint, _ sil: Bool, r: Double = 10) {
    circle(ctx, at.x, at.y, r, c(Self.arm, sil))
    if sil { return }
    let n = CGPoint(x: -dir.y, y: dir.x)
    for k in -1...1 {
      let st = CGPoint(x: at.x + n.x * Double(k) * 4.2 + dir.x * 2, y: at.y + n.y * Double(k) * 4.2 + dir.y * 2)
      var p = Path()
      p.move(to: st)
      p.addLine(to: CGPoint(x: st.x + dir.x * 7, y: st.y + dir.y * 7))
      ctx.stroke(p, with: .color(Self.ink), style: StrokeStyle(lineWidth: 2, lineCap: .round))
    }
  }

  private func antenna(_ base: GraphicsContext, _ wig: Double, _ sil: Bool) {
    var ctx = base
    ctx.translateBy(x: 118, y: 31)
    ctx.rotate(by: .radians(wig))
    var p = Path()
    p.move(to: .zero)
    p.addCurve(to: CGPoint(x: 26, y: -8), control1: CGPoint(x: 6, y: -8), control2: CGPoint(x: 18, y: -12))
    p.addCurve(to: CGPoint(x: 24, y: 4), control1: CGPoint(x: 34, y: -4), control2: CGPoint(x: 30, y: 8))
    p.addCurve(to: CGPoint(x: 42, y: -12), control1: CGPoint(x: 18, y: 0), control2: CGPoint(x: 26, y: -14))
    ctx.stroke(p, with: .color(sil ? Self.sil : Self.ink), style: StrokeStyle(lineWidth: sil ? 3.4 : 2.6, lineCap: .round))
  }

  private func prop(_ ctx: GraphicsContext, _ sil: Bool, _ t: Double) {
    switch pose {
    case .idle, .cheer:
      return
    case .coffee:
      rrect(ctx, 116, 104, 146, 142, 7, c(Color(argb: 0xFFD9E8F1), sil))
      if !sil {
        rrect(ctx, 120, 107, 142, 113, 3, .color(Color(argb: 0xFF1D2433)))
        for i in 0..<2 {
          let x = 126.0 + Double(i) * 9
          let dy = (t * 12 + Double(i) * 6).truncatingRemainder(dividingBy: 12)
          var p = Path()
          p.move(to: CGPoint(x: x, y: 100 - dy))
          p.addQuadCurve(to: CGPoint(x: x, y: 90 - dy), control: CGPoint(x: x - 4, y: 95 - dy))
          p.addQuadCurve(to: CGPoint(x: x, y: 80 - dy), control: CGPoint(x: x + 4, y: 85 - dy))
          ctx.stroke(p, with: .color(Color(argb: 0xFFB9CBE0).opacity((1 - dy / 12) * 0.9)),
                     style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
      }
      hand(ctx, CGPoint(x: 146, y: 125), CGPoint(x: -1, y: 0), sil, r: 12)
    case .laptop:
      var lid = Path()
      lid.move(to: CGPoint(x: 52, y: 94))
      lid.addLine(to: CGPoint(x: 108, y: 90))
      lid.addLine(to: CGPoint(x: 112, y: 124))
      lid.addLine(to: CGPoint(x: 56, y: 128))
      lid.closeSubpath()
      ctx.fill(lid, with: c(Color(argb: 0xFF1C3557), sil))
      rrect(ctx, 56, 124, 132, 131, 3.5, c(Color(argb: 0xFF1C3557), sil))
      if !sil { circle(ctx, 82, 109, 5.5, .color(Color(argb: 0xFF5FB2FF))) }
      hand(ctx, CGPoint(x: 56, y: 122), CGPoint(x: 1, y: 0), sil, r: 12)
    case .envelope:
      var e = ctx
      e.translateBy(x: 58, y: 140)
      e.rotate(by: .radians(-0.16))
      let r = CGRect(x: -27, y: -18, width: 54, height: 36)
      e.fill(Path(roundedRect: r, cornerRadius: 4), with: c(Color(argb: 0xFFF59E0B), sil))
      if !sil {
        var flap = Path()
        flap.move(to: CGPoint(x: r.minX, y: r.minY))
        flap.addLine(to: CGPoint(x: 0, y: 4))
        flap.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        flap.closeSubpath()
        e.fill(flap, with: .color(Color(argb: 0xFFFBC54A)))
        var bottom = Path()
        bottom.move(to: CGPoint(x: r.minX, y: r.maxY))
        bottom.addLine(to: CGPoint(x: -4, y: 0))
        bottom.addLine(to: CGPoint(x: 4, y: 0))
        bottom.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        bottom.closeSubpath()
        e.fill(bottom, with: .color(Color(argb: 0xFFF7B32B)))
      }
      hand(ctx, CGPoint(x: 64, y: 154), CGPoint(x: 0, y: -1), sil, r: 12)
    case .idea:
      circle(ctx, 100, 126, 18, c(Color(argb: 0xFFFFC83D), sil))
      rrect(ctx, 93, 141, 107, 150, 3, c(Color(argb: 0xFF4A5568), sil))
      if !sil {
        var p = Path()
        p.move(to: CGPoint(x: 96, y: 140))
        p.addLine(to: CGPoint(x: 96, y: 128))
        p.addCurve(to: CGPoint(x: 100, y: 126), control1: CGPoint(x: 90, y: 118), control2: CGPoint(x: 104, y: 116))
        p.addCurve(to: CGPoint(x: 104, y: 128), control1: CGPoint(x: 96, y: 132), control2: CGPoint(x: 110, y: 122))
        p.addLine(to: CGPoint(x: 104, y: 140))
        ctx.stroke(p, with: .color(Self.ink), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        let g = 0.5 + 0.5 * sin(t * 4)
        circle(ctx, 100, 126, 24 + g * 4, .color(Color(argb: 0xFFFFE27A).opacity(0.25 * g)))
      }
      hand(ctx, CGPoint(x: 80, y: 130), CGPoint(x: 1, y: 0), sil, r: 11)
      hand(ctx, CGPoint(x: 120, y: 130), CGPoint(x: -1, y: 0), sil, r: 11)
    case .phone:
      rrect(ctx, 114, 104, 138, 146, 5, c(Color(argb: 0xFF1F2937), sil))
      if !sil { rrect(ctx, 117, 108, 135, 140, 3, .color(Color(argb: 0xFFFF6FB5))) }
      hand(ctx, CGPoint(x: 127, y: 142), CGPoint(x: 0, y: -1), sil, r: 11)
    }
  }

  private func drawFace(_ base: GraphicsContext, _ bob: Double, _ blink: Double, _ color: Color) {
    var ctx = base
    ctx.translateBy(x: 0, y: bob)
    let eyes = [CGPoint(x: 90, y: 74), CGPoint(x: 109, y: 74)]
    let stroke = StrokeStyle(lineWidth: 2.8, lineCap: .round)
    switch face {
    case .happy:
      for e in eyes {
        let h = max(1.2, 7.6 * (1 - blink))
        ctx.fill(Path(ellipseIn: CGRect(x: e.x - 2.8, y: e.y - h / 2, width: 5.6, height: h)), with: .color(color))
      }
      var m = Path()
      m.move(to: CGPoint(x: 91, y: 86))
      m.addQuadCurve(to: CGPoint(x: 111, y: 83), control: CGPoint(x: 100, y: 94))
      ctx.stroke(m, with: .color(color), style: stroke)
    case .sleepy:
      for e in eyes {
        var p = Path()
        p.move(to: CGPoint(x: e.x - 4, y: e.y))
        p.addQuadCurve(to: CGPoint(x: e.x + 4, y: e.y), control: CGPoint(x: e.x, y: e.y + 4))
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
      }
      var m = Path()
      m.move(to: CGPoint(x: 95, y: 87))
      m.addQuadCurve(to: CGPoint(x: 105, y: 87), control: CGPoint(x: 100, y: 90))
      ctx.stroke(m, with: .color(color), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
    case .dizzy:
      let thin = StrokeStyle(lineWidth: 2.4, lineCap: .round)
      for e in eyes {
        var p = Path()
        p.move(to: CGPoint(x: e.x - 3.5, y: e.y - 3.5))
        p.addLine(to: CGPoint(x: e.x + 3.5, y: e.y + 3.5))
        p.move(to: CGPoint(x: e.x + 3.5, y: e.y - 3.5))
        p.addLine(to: CGPoint(x: e.x - 3.5, y: e.y + 3.5))
        ctx.stroke(p, with: .color(color), style: thin)
      }
      var m = Path()
      m.move(to: CGPoint(x: 91, y: 88))
      m.addQuadCurve(to: CGPoint(x: 97, y: 88), control: CGPoint(x: 94, y: 84))
      m.addQuadCurve(to: CGPoint(x: 103, y: 88), control: CGPoint(x: 100, y: 92))
      m.addQuadCurve(to: CGPoint(x: 109, y: 88), control: CGPoint(x: 106, y: 84))
      ctx.stroke(m, with: .color(color), style: thin)
    case .wow:
      for e in eyes {
        let h = max(1.2, 9 * (1 - blink))
        ctx.fill(Path(ellipseIn: CGRect(x: e.x - 3.5, y: e.y - h / 2, width: 7, height: h)), with: .color(color))
        if blink < 0.5 {
          ctx.fill(Path(ellipseIn: CGRect(x: e.x + 1.3 - 1.3, y: e.y - 1.6 - 1.3, width: 2.6, height: 2.6)),
                   with: .color(.white.opacity(0.9)))
        }
      }
      ctx.fill(Path(ellipseIn: CGRect(x: 96, y: 84, width: 8, height: 10)), with: .color(color))
    }
  }

  private func fillLayers(_ base: GraphicsContext, _ t: Double) {
    let tot = total
    if tot <= 0.001 { return }
    let list = layers.isEmpty ? [FillLayer(color: Self.body, amount: tot)] : layers
    let amp = 2.0 + slosh * 6
    var ctx = base
    ctx.blendMode = .sourceAtop
    var acc = 0.0
    let span = Self.fillBottom - Self.fillTop
    for (li, layer) in list.enumerated() {
      let dim = highlight != nil && highlight != li
      let a0 = acc
      let a1 = min(acc + layer.amount, tot)
      acc += layer.amount
      if a1 <= a0 { break }
      let yBottom = Self.fillBottom - a0 * span + 0.6
      let yTop = Self.fillBottom - a1 * span
      let shade = GraphicsContext.Shading.color(dim ? layer.color.opacity(0.25) : layer.color)
      if a1 < tot - 1e-6 {
        ctx.fill(Path(CGRect(x: -20, y: yTop, width: Self.vw + 40, height: yBottom - yTop)), with: shade)
        continue
      }
      var p = Path()
      p.move(to: CGPoint(x: -20, y: yBottom))
      var x = -20.0
      while x <= Self.vw + 20 {
        let y = yTop + sin(x / 18 + t * 3.2) * amp * 0.6 + sin(x / 9 - t * 2.1) * amp * 0.4
        p.addLine(to: CGPoint(x: x, y: y))
        x += 4
      }
      p.addLine(to: CGPoint(x: Self.vw + 20, y: yBottom))
      p.closeSubpath()
      ctx.fill(p, with: shade)
    }
  }
}

/// Oru on a card: full colour, gently animated.
@available(iOS 16.0, *)
struct MascotView: View {
  let pose: MascotPose
  let face: MascotFace
  @State private var offset = Double.random(in: 0..<10)

  var body: some View {
    Looping(fps: 30) { t in
      Canvas { ctx, size in
        MascotPainter(pose: pose, face: face).paint(ctx, size, t + offset)
      }
    }
  }
}

// MARK: - Root view

@available(iOS 16.0, *)
struct OruvHomeRoot: View {
  @ObservedObject var model: OruvHomeModel

  var body: some View {
    Group {
      if let s = model.snap {
        HomeScreen(s: s)
      } else {
        Color.white
      }
    }
    .environmentObject(model)
  }
}

@available(iOS 16.0, *)
struct HomeScreen: View {
  @EnvironmentObject var model: OruvHomeModel
  let s: HomeSnap

  var body: some View {
    GeometryReader { geo in
      let stageH = max(280, geo.size.height - 380)
      ScrollView(.vertical, showsIndicators: false) {
        VStack(spacing: 0) {
          header.padding(.horizontal, 16).padding(.top, 6)
          Spacer().frame(height: 8)
          HomeHeadline(h: s.headline)
          HomeStage(s: s)
            .frame(width: geo.size.width - 48, height: stageH - 30)
            .padding(EdgeInsets(top: 18, leading: 24, bottom: 12, trailing: 24))
          HomeActions(a: s.action).padding(.horizontal, 24)
          Spacer().frame(height: 40)
          StatsSection(s: s).padding(.horizontal, 16)
          Spacer().frame(height: 30)
          SectionTitle(title: "Scheduled shields", trailing: "\(s.shieldsOn) on")
          LazyVStack(spacing: 10) {
            ForEach(s.shields) { sh in
              Reveal(id: "shield-\(sh.id)") { ShieldCardView(sh: sh) }
            }
          }
          .padding(.horizontal, 16)
          newShield.padding(.horizontal, 16).padding(.top, 12)
          Spacer().frame(height: 30)
          SectionTitle(title: "10-day challenges", trailing: "\(s.challengesActive) active")
          LazyVStack(spacing: 10) {
            ForEach(s.challenges) { c in
              Reveal(id: "challenge-\(c.id)") { ChallengeCardView(c: c) }
            }
          }
          .padding(.horizontal, 16)
          Spacer().frame(height: 30)
        }
      }
    }
    .background(Color.white)
  }

  private var header: some View {
    HStack(spacing: 0) {
      Button { model.send("streak") } label: { StreakBadge(streak: s.streak) }
        .buttonStyle(PressStyle())
      Spacer(minLength: 8)
      Button { model.send("status") } label: { StatusPill(st: s.status) }
        .buttonStyle(PressStyle())
        .disabled(!s.status.tappable)
      Spacer(minLength: 8)
      Button { model.send("settings") } label: {
        Image(systemName: "gearshape.fill")
          .font(.system(size: 17, weight: .bold))
          .foregroundColor(OC.ink)
          .frame(width: 36, height: 36)
          .background(Circle().fill(Color(argb: 0xFFF1F4F8)))
      }
      .buttonStyle(PressStyle())
    }
  }

  private var newShield: some View {
    Button { model.send("newShield") } label: {
      HStack(spacing: 6) {
        Image(systemName: "plus").font(.system(size: 17, weight: .bold))
        Text("New shield").font(oFont(14))
      }
      .foregroundColor(OC.blue)
      .frame(maxWidth: .infinity)
      .frame(height: 54)
      .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color(argb: 0xFFDCE4EE), lineWidth: 1.5))
      .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle(scale: 0.97))
  }
}

/// Slides a card up into place the first time it scrolls into view.
@available(iOS 16.0, *)
struct Reveal<Content: View>: View {
  @EnvironmentObject var model: OruvHomeModel
  let id: String
  @ViewBuilder let content: () -> Content
  @State private var shown = false

  var body: some View {
    let on = shown || model.revealed.contains(id)
    content()
      .opacity(on ? 1 : 0)
      .offset(y: on ? 0 : 60)
      .onAppear {
        guard !model.revealed.contains(id) else { return }
        model.revealed.insert(id)
        withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { shown = true }
      }
  }
}

@available(iOS 16.0, *)
struct SectionTitle: View {
  let title: String
  let trailing: String

  var body: some View {
    HStack(spacing: 8) {
      Text(title).font(oFont(20)).foregroundColor(OC.ink)
      Text(trailing)
        .font(oFont(11, .black))
        .foregroundColor(OC.muted)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 10).fill(OC.field))
      Spacer()
    }
    .padding(EdgeInsets(top: 0, leading: 20, bottom: 12, trailing: 20))
  }
}

// MARK: - Header pieces

@available(iOS 16.0, *)
struct StreakBadge: View {
  let streak: Int

  var body: some View {
    ZStack(alignment: .topLeading) {
      Text("\(streak)")
        .font(oFont(15, .black))
        .foregroundColor(.white)
        .frame(width: 34, height: 34)
        .background(Circle().fill(OC.blue))
        .offset(y: 4)
      Looping(fps: 30) { t in
        Image(systemName: "flame.fill")
          .font(.system(size: 15, weight: .bold))
          .foregroundColor(Color(argb: 0xFFFF8A1F))
          .rotationEffect(.radians(sin(t * 6) * 0.12))
      }
      .frame(width: 18, height: 18)
      .offset(x: 24, y: -2)
    }
    .frame(width: 42, height: 40, alignment: .topLeading)
  }
}

@available(iOS 16.0, *)
struct StatusPill: View {
  let st: HomeSnap.Status

  var body: some View {
    let color = Color(argb: st.color)
    HStack(spacing: 6) {
      Looping(fps: 30) { t in
        let p = st.pulse ? 0.5 + 0.5 * sin(t * 4) : 1
        Circle().fill(color.opacity(0.4 + 0.6 * p))
      }
      .frame(width: 8, height: 8)
      Text(st.label).font(oFont(12, .black)).foregroundColor(color).lineLimit(1)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 6)
    .background(RoundedRectangle(cornerRadius: 16).fill(color.opacity(0.1)))
    .animation(.easeInOut(duration: 0.3), value: st)
  }
}

// MARK: - Headline

@available(iOS 16.0, *)
struct HomeHeadline: View {
  let h: HomeSnap.Headline

  var body: some View {
    VStack(spacing: 0) {
      if h.mode == "clock", let end = h.endMs {
        TimelineView(.periodic(from: .now, by: 1)) { tl in
          let left = max(0, Int((end / 1000 - tl.date.timeIntervalSince1970).rounded(.up)))
          Text(fmtClock(min(left, 86400)))
            .font(oFont(46, .black).monospacedDigit())
            .foregroundColor(Color(argb: h.color ?? 0xFF1273EB))
        }
      } else {
        Text(fmtMin(h.minutes ?? 0))
          .font(oFont(46, .black))
          .foregroundColor(OC.blue)
          .modifier(NumericText(value: Double(h.minutes ?? 0)))
      }
      if let sub = h.sub {
        Text(sub).font(oFont(13, .bold)).foregroundColor(OC.muted)
      }
    }
    .animation(.spring(response: 0.45, dampingFraction: 0.7), value: h)
  }
}

struct NumericText: ViewModifier {
  let value: Double
  func body(content: Content) -> some View {
    if #available(iOS 17.0, *) {
      content.contentTransition(.numericText(value: value))
    } else {
      content
    }
  }
}

// MARK: - Stage: Oru, the dome and the apps

@available(iOS 16.0, *)
struct HomeStage: View {
  @EnvironmentObject var model: OruvHomeModel
  let s: HomeSnap

  @State private var bubble: Int?
  @State private var bubbleKey = 0
  @State private var pokeAt: Date = .distantPast

  private static let badges = [9, 3, 12, 5, 2, 7, 4, 1, 6, 8, 2, 3]
  private static let scatter: [CGPoint] = [
    CGPoint(x: 0.12, y: 0.18), CGPoint(x: 0.86, y: 0.14), CGPoint(x: 0.08, y: 0.62), CGPoint(x: 0.9, y: 0.58),
    CGPoint(x: 0.2, y: 0.9), CGPoint(x: 0.8, y: 0.9), CGPoint(x: 0.5, y: 0.02), CGPoint(x: 0.04, y: 0.4),
    CGPoint(x: 0.96, y: 0.36), CGPoint(x: 0.5, y: 0.99), CGPoint(x: 0.28, y: 0.02), CGPoint(x: 0.72, y: 0.02),
  ]
  private let tile: CGFloat = 38

  var body: some View {
    GeometryReader { geo in
      let w = geo.size.width, h = geo.size.height
      let center = CGPoint(x: w / 2, y: h * 0.5)
      let radius = min(w, h) * 0.46
      let st = s.stage
      let color = Color(argb: st.color)
      let mascotBox = CGRect(x: center.x - radius * 0.72, y: center.y - radius * 0.82,
                             width: radius * 1.44, height: radius * 1.62)

      TimelineView(.animation(minimumInterval: 1 / 60, paused: !model.front)) { tl in
        let now = tl.date
        let t = now.timeIntervalSinceReferenceDate
        let ov = model.onValues(now)
        let a = ov.a, dome = ov.dome
        let poke = min(1, max(0, now.timeIntervalSince(pokeAt) / 0.65))
        let slosh = 1 - Ease.outQuad(min(1, max(0, now.timeIntervalSince(model.sloshAt) / 1.6)))
        let squish = 0.06 * sin(poke * .pi * 3) * (1 - poke)

        ZStack(alignment: .topLeading) {
          // Dome and ring.
          Canvas { ctx, _ in
            drawDome(ctx, t: t, center: center, radius: radius * (0.6 + 0.4 * dome),
                     opacity: min(1, max(0, a)) * (st.onBreak ? 0.35 : 1), progress: ringLeft(now), color: color)
          }
          .allowsHitTesting(false)

          // Oru, filling up with each shield's colour.
          Canvas { ctx, size in
            MascotPainter(
              pose: MascotPose(rawValue: st.pose) ?? .idle,
              face: bubble != nil && poke < 1 ? .wow : (MascotFace(rawValue: st.face) ?? .happy),
              silhouette: true,
              layers: s.totals.map { FillLayer(color: Color(argb: $0.color), amount: $0.share) },
              fill: model.fill.value(now, Ease.outCubic),
              slosh: slosh,
              highlight: bubble.flatMap { $0 >= 0 ? $0 : nil }
            ).paint(ctx, size, t)
          }
          .scaleEffect(x: 1 + squish, y: 1 - squish, anchor: .bottom)
          .frame(width: mascotBox.width, height: mascotBox.height)
          .contentShape(Rectangle())
          .onTapGesture(coordinateSpace: .local) { p in tapMascot(p, mascotBox.size) }
          .offset(x: mascotBox.minX, y: mascotBox.minY)

          // Apps: scattered and tempting when off, orbiting and locked when on.
          ForEach(Array(st.apps.enumerated()), id: \.element.id) { i, app in
            let n = Double(st.apps.count)
            let sc = Self.scatter[i % Self.scatter.count]
            let off = CGPoint(x: sc.x * w + sin(t * 1.3 + Double(i)) * 5, y: sc.y * h + cos(t * 1.7 + Double(i) * 2) * 6)
            let ang = -Double.pi / 2 + Double(i) / n * .pi * 2 + t * 0.12
            let orbit = CGPoint(x: center.x + cos(ang) * radius, y: center.y + sin(ang) * radius)
            let k = Ease.inOutBack(min(1, max(0, a * 1.3 - Double(i) * 0.04)))
            let p = CGPoint(x: off.x + (orbit.x - off.x) * k, y: off.y + (orbit.y - off.y) * k)
            let wobble = sin(t * 2.4 + Double(i) * 1.3) * 0.1 * (1 - k)
            Button { model.send("app", ["id": app.id]) } label: {
              AppTileView(app: app, size: tile, locked: st.guarding && !st.onBreak,
                          badge: a > 0.5 ? nil : Self.badges[i % Self.badges.count])
            }
            .buttonStyle(PressStyle())
            .scaleEffect(1 - 0.16 * k)
            .rotationEffect(.radians(wobble))
            .opacity(st.onBreak ? 0.5 : 1)
            .position(p)
            .transition(.scale.combined(with: .opacity))
          }

          // Which shield the colour you tapped belongs to.
          if let i = bubble {
            BubbleCard(s: s, index: i)
              .id(bubbleKey)
              .frame(width: w)
              .offset(y: max(0, mascotBox.minY - 30))
              .allowsHitTesting(false)
              .transition(.scale(scale: 0.6).combined(with: .opacity))
          }
        }
        .frame(width: w, height: h, alignment: .topLeading)
      }
    }
  }

  /// Share of the session or scheduled window still to go.
  private func ringLeft(_ now: Date) -> Double {
    guard let a = s.stage.ringStartMs, let b = s.stage.ringEndMs, b > a else { return 1 }
    return min(1, max(0, (b / 1000 - now.timeIntervalSince1970) / ((b - a) / 1000)))
  }

  private func tapMascot(_ p: CGPoint, _ box: CGSize) {
    let sc = min(box.width / MascotPainter.vw, box.height / MascotPainter.vh)
    let oy = (box.height - MascotPainter.vh * sc) / 2
    let vy = (p.y - oy) / sc
    let f = (MascotPainter.fillBottom - vy) / (MascotPainter.fillBottom - MascotPainter.fillTop)
    let shares = s.totals.map(\.share)
    var pick = -1
    if f <= s.progress && !shares.isEmpty {
      var acc = 0.0
      pick = shares.count - 1
      for (i, sh) in shares.enumerated() {
        acc += sh
        if f <= acc { pick = i; break }
      }
    }
    UISelectionFeedbackGenerator().selectionChanged()
    pokeAt = Date()
    model.sloshAt = Date()
    withAnimation(.spring(response: 0.38, dampingFraction: 0.7)) {
      bubble = pick
      bubbleKey += 1
    }
    let key = bubbleKey
    DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) {
      if bubbleKey == key { withAnimation(.easeIn(duration: 0.3)) { bubble = nil } }
    }
  }

  private func drawDome(_ ctx: GraphicsContext, t: Double, center: CGPoint, radius: Double, opacity: Double,
                        progress: Double, color: Color) {
    if opacity <= 0.01 { return }
    let r = radius + sin(t * 1.6) * 2
    func arc(_ rad: Double, _ start: Double, _ sweep: Double) -> Path {
      var p = Path()
      p.addArc(center: center, radius: rad, startAngle: .radians(start), endAngle: .radians(start + sweep), clockwise: false)
      return p
    }
    ctx.stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
               with: .color(color.opacity(0.12 * opacity)), lineWidth: 6)
    if progress > 0 {
      ctx.stroke(arc(r, -.pi / 2, .pi * 2 * progress), with: .color(color.opacity(opacity)),
                 style: StrokeStyle(lineWidth: 6, lineCap: .round))
    }
    ctx.stroke(arc(r + 9, t * 0.9, 0.6), with: .color(color.opacity(0.35 * opacity)),
               style: StrokeStyle(lineWidth: 5, lineCap: .round))
    for i in 0..<5 {
      let ang = Double(i) * 1.26 + 0.4
      let tw = 0.5 + 0.5 * sin(t * 3 + Double(i) * 1.7)
      let p = CGPoint(x: center.x + cos(ang) * (r + 22), y: center.y + sin(ang) * (r + 22))
      let st = 2 + tw * 3
      var path = Path()
      path.move(to: CGPoint(x: p.x - st, y: p.y))
      path.addLine(to: CGPoint(x: p.x + st, y: p.y))
      path.move(to: CGPoint(x: p.x, y: p.y - st))
      path.addLine(to: CGPoint(x: p.x, y: p.y + st))
      ctx.stroke(path, with: .color(color.opacity(tw * 0.6 * opacity)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
    }
  }
}

@available(iOS 16.0, *)
struct BubbleCard: View {
  let s: HomeSnap
  let index: Int

  var body: some View {
    let (dot, title, sub, trailing) = content
    HStack(spacing: 0) {
      Image(systemName: "shield.fill")
        .font(.system(size: 13, weight: .bold))
        .foregroundColor(.white)
        .frame(width: 26, height: 26)
        .background(RoundedRectangle(cornerRadius: 9).fill(dot))
      VStack(alignment: .leading, spacing: 0) {
        Text(title).font(oFont(13.5, .black)).foregroundColor(OC.ink)
        Text(sub).font(oFont(11, .bold)).foregroundColor(OC.muted)
      }
      .padding(.leading, 10)
      Text(trailing).font(oFont(17, .black)).foregroundColor(dot).padding(.leading, 12)
    }
    .padding(EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 14))
    .background(RoundedRectangle(cornerRadius: 18).fill(Color.white).shadow(color: .black.opacity(0.14), radius: 9, y: 6))
  }

  private var content: (Color, String, String, String) {
    if index < 0 || index >= s.totals.count {
      let left = max(0, s.goal - s.focused)
      return left == 0
        ? (OC.green, "Goal reached!", "Oru is full for today", "🎉")
        : (Color(argb: 0xFF94A3B8), "Room to fill", "Shield up to reach \(fmtMin(s.goal))", "\(fmtMin(left)) to go")
    }
    let t = s.totals[index]
    let sub = t.live ? "Running right now"
      : t.when.isEmpty ? "Today"
      : t.when.count == 1 ? t.when[0] : "\(t.when.count) sessions today"
    return (Color(argb: t.color), t.name, sub, fmtMin(t.minutes))
  }
}

/// One app: its real icon (Apple draws it from the token), with a lock or a
/// fake notification count around it.
@available(iOS 16.0, *)
struct AppTileView: View {
  let app: HomeApp
  let size: CGFloat
  var locked = false
  var badge: Int? = nil

  var body: some View {
    if let token = app.token {
      TokenTileView(token: token, isCategory: app.cat, size: size, radius: size * 0.26, pad: size * 0.3,
                    locked: locked, badge: badge)
        .frame(width: size * 1.6, height: size * 1.6)
        .background(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(Color.white)
          .frame(width: size, height: size)
          .shadow(color: .black.opacity(0.12), radius: 4, y: 3))
    } else {
      PlainIcon(app: app, size: size)
        .frame(width: size * 1.6, height: size * 1.6)
    }
  }
}

/// Stand-in for an app with no token (sample data).
struct PlainIcon: View {
  let app: HomeApp
  let size: CGFloat

  var body: some View {
    RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
      .fill(Color(argb: app.color))
      .frame(width: size, height: size)
      .overlay(Text(String(app.name.prefix(1))).font(.system(size: size * 0.45, weight: .black, design: .rounded))
        .foregroundColor(.white))
  }
}

/// A plain app icon, no badges.
@available(iOS 16.0, *)
struct AppIconView: View {
  let app: HomeApp
  let size: CGFloat

  var body: some View {
    if let token = app.token {
      TokenIconView(token: token, isCategory: app.cat)
        .frame(width: size, height: size)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
    } else {
      PlainIcon(app: app, size: size)
    }
  }
}

// MARK: - Actions

@available(iOS 16.0, *)
struct HomeActions: View {
  @EnvironmentObject var model: OruvHomeModel
  let a: HomeSnap.Action

  var body: some View {
    Group {
      switch a.mode {
      case "sched":
        pill(a.label ?? "", color: Color(argb: a.color ?? 0xFF1273EB), height: 58, font: 16) { model.send("schedEdit") }
      case "start":
        pill("Start blocking", color: OC.blue, height: 58, font: 17) { model.send("start") }
      case "resume":
        pill("Resume shield now", color: Color(argb: a.color ?? 0xFF1273EB), height: 54, font: 16) { model.send("resume") }
      default:
        let strict = a.strict ?? false
        HStack(spacing: 10) {
          Button { model.send("break") } label: {
            HStack(spacing: 6) {
              Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(strict ? OC.muted : OC.brown)
              Text("\(a.breakMinutes ?? 5)-min break").font(oFont(14, .black)).foregroundColor(strict ? OC.muted : OC.ink)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Capsule().fill(OC.field))
          }
          .buttonStyle(PressStyle())
          HoldButton(label: strict ? "Hold to end" : "End shield", hold: strict ? 3 : 0.8) {
            model.send("end", haptic: false)
          }
        }
      }
    }
    .transition(.asymmetric(insertion: .offset(y: 20).combined(with: .opacity), removal: .opacity))
    .animation(.spring(response: 0.38, dampingFraction: 0.7), value: a)
  }

  private func pill(_ label: String, color: Color, height: CGFloat, font: CGFloat, _ tap: @escaping () -> Void) -> some View {
    Button(action: tap) {
      HStack(spacing: 8) {
        Image(systemName: "shield.fill").font(.system(size: font, weight: .bold))
        Text(label).font(oFont(font, .black)).lineLimit(1)
      }
      .foregroundColor(.white)
      .padding(.horizontal, 16)
      .frame(maxWidth: .infinity)
      .frame(height: height)
      .background(Capsule().fill(color))
    }
    .buttonStyle(PressStyle())
  }
}

/// Press and hold to confirm. The pill fills while held; letting go early
/// drains it again.
@available(iOS 16.0, *)
struct HoldButton: View {
  let label: String
  let hold: Double
  let onDone: () -> Void

  @State private var progress: CGFloat = 0
  @State private var pressing = false
  @State private var white = false
  @State private var startedAt = Date()
  @State private var startValue: CGFloat = 0
  @State private var work: [DispatchWorkItem] = []
  @State private var done = false

  var body: some View {
    ZStack {
      Capsule().fill(OC.ink.opacity(0.1))
      GeometryReader { g in
        Rectangle().fill(OC.ink.opacity(0.85)).frame(width: g.size.width * progress)
      }
      HStack(spacing: 6) {
        Image(systemName: "lock.open.fill").font(.system(size: 15, weight: .bold))
        Text(pressing || progress > 0 && !done ? "Keep holding…" : label).font(oFont(14, .black))
      }
      .foregroundColor(white ? .white : OC.ink)
    }
    .frame(height: 50)
    .clipShape(Capsule())
    .scaleEffect(pressing ? 0.96 : 1)
    .animation(.easeOut(duration: 0.15), value: pressing)
    .contentShape(Capsule())
    .gesture(
      DragGesture(minimumDistance: 0)
        .onChanged { _ in if !pressing { press() } }
        .onEnded { _ in release() }
    )
  }

  private func press() {
    guard !done else { return }
    pressing = true
    UISelectionFeedbackGenerator().selectionChanged()
    startedAt = Date()
    startValue = current()
    let left = hold * Double(1 - startValue)
    withAnimation(.linear(duration: left)) { progress = 1 }
    let half = DispatchWorkItem { white = true }
    let finish = DispatchWorkItem {
      guard pressing else { return }
      done = true
      UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
      onDone()
    }
    work.forEach { $0.cancel() }
    work = [half, finish]
    DispatchQueue.main.asyncAfter(deadline: .now() + max(0, hold * 0.5 - hold * Double(startValue)), execute: half)
    DispatchQueue.main.asyncAfter(deadline: .now() + left, execute: finish)
  }

  private func current() -> CGFloat {
    guard pressing else { return 0 }
    return min(1, startValue + CGFloat(Date().timeIntervalSince(startedAt) / hold))
  }

  private func release() {
    guard pressing, !done else { return }
    let now = current()
    pressing = false
    work.forEach { $0.cancel() }
    work = []
    white = false
    var tx = Transaction()
    tx.disablesAnimations = true
    withTransaction(tx) { progress = now }
    withAnimation(.linear(duration: hold * Double(now))) { progress = 0 }
  }
}

// MARK: - Stats

@available(iOS 16.0, *)
struct StatsSection: View {
  @EnvironmentObject var model: OruvHomeModel
  let s: HomeSnap

  var body: some View {
    VStack(spacing: 10) {
      ProtectedCard(s: s)
      HStack(alignment: .top, spacing: 10) {
        UrgesCard(u: s.urges).frame(maxHeight: .infinity)
        Button { model.send("screenTime") } label: {
          ScreenTimeCard(allowed: s.screenTimeAllowed).frame(maxHeight: .infinity)
        }
        .buttonStyle(PressStyle(scale: 0.97))
      }
      .fixedSize(horizontal: false, vertical: true)
    }
  }
}

@available(iOS 16.0, *)
struct ProtectedCard: View {
  let s: HomeSnap
  @State private var showRest = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text("Protected today").font(oFont(12.5, .black)).foregroundColor(OC.blue)
          Text(fmtMin(s.focused)).font(oFont(30, .black)).foregroundColor(OC.ink)
            .modifier(NumericText(value: Double(s.focused)))
          Text("of your \(fmtMin(s.goal)) goal").font(oFont(12, .bold)).foregroundColor(OC.inkSoft)
        }
        Spacer()
        ProgressRing(value: s.progress)
      }
      GeometryReader { g in
        HStack(spacing: 0) {
          ForEach(Array(s.totals.enumerated()), id: \.offset) { _, t in
            Rectangle().fill(Color(argb: t.color))
              .frame(width: max(0, g.size.width * t.share - 2))
              .padding(.trailing, 2)
          }
          Spacer(minLength: 0)
        }
        .background(Color.white)
        .animation(.easeOut(duration: 0.9), value: s.totals)
      }
      .frame(height: 14)
      .clipShape(RoundedRectangle(cornerRadius: 8))
      .padding(.top, 14)
      .padding(.bottom, 6)
      if s.totals.isEmpty {
        Text("No protected time yet. Start a shield and Oru starts filling up.")
          .font(oFont(12.5, .bold)).foregroundColor(OC.inkSoft).padding(.top, 6)
      } else {
        // Biggest shield first; with three or more, the rest fold into one row.
        let ranked = s.totals.sorted { $0.minutes > $1.minutes }
        let rest = Array(ranked.dropFirst())
        TotalRow(t: ranked[0], note: rest.isEmpty ? nil : "Most protected")
        if rest.count == 1 {
          TotalRow(t: rest[0], note: nil)
        } else if rest.count > 1 {
          Button {
            withAnimation(.easeOut(duration: 0.25)) { showRest.toggle() }
          } label: {
            HStack(spacing: 0) {
              HStack(spacing: -4) {
                ForEach(Array(rest.prefix(3).enumerated()), id: \.offset) { _, t in
                  Circle().fill(Color(argb: t.color)).frame(width: 12, height: 12)
                    .overlay(Circle().stroke(Color(argb: 0xFFEEF5FF), lineWidth: 1.5))
                }
              }
              Text("\(rest.count) more shields").font(oFont(13.5)).foregroundColor(OC.ink).padding(.leading, 10)
              if rest.contains(where: \.live) { LiveTag().padding(.leading, 8) }
              Spacer(minLength: 8)
              Text(fmtMin(rest.reduce(0) { $0 + $1.minutes })).font(oFont(13.5, .black)).foregroundColor(OC.ink)
              Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundColor(OC.muted)
                .rotationEffect(.degrees(showRest ? 180 : 0)).padding(.leading, 6)
            }
            .padding(.top, 10)
            .contentShape(Rectangle())
          }
          .buttonStyle(PressStyle(scale: 0.98))
          .overlay(alignment: .top) { Rectangle().fill(Color(argb: 0xFFDCE9FB)).frame(height: 1) }
          .padding(.top, 4)
          if showRest {
            ForEach(Array(rest.enumerated()), id: \.offset) { _, t in TotalRow(t: t, note: nil) }
              .transition(.opacity)
          }
        }
      }
    }
    .padding(EdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18))
    .background(
      RoundedRectangle(cornerRadius: 24, style: .continuous)
        .fill(LinearGradient(colors: [Color(argb: 0xFFEAF3FF), Color(argb: 0xFFF6F9FF)],
                             startPoint: .topLeading, endPoint: .bottomTrailing))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color(argb: 0xFFDCE9FB), lineWidth: 1.5))
    )
  }
}

/// One shield in the Protected today card: name and minutes, with when it
/// ran on a smaller second line.
@available(iOS 16.0, *)
struct TotalRow: View {
  let t: HomeSnap.Total
  let note: String?

  var times: String {
    switch t.when.count {
    case 0: return ""
    case 1: return t.when[0]
    default: return "\(t.when.count) times · latest \(t.when[0])"
    }
  }

  var body: some View {
    let sub = [note, times.isEmpty ? nil : times].compactMap { $0 }.joined(separator: " · ")
    HStack(spacing: 0) {
      Circle().fill(Color(argb: t.color)).frame(width: 12, height: 12)
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 8) {
          Text(t.name).font(oFont(13.5)).foregroundColor(OC.ink).lineLimit(1)
          if t.live { LiveTag() }
        }
        if !sub.isEmpty {
          Text(sub).font(oFont(11.5, .bold)).foregroundColor(OC.muted).lineLimit(1)
        }
      }
      .padding(.leading, 10)
      Spacer(minLength: 8)
      Text(fmtMin(t.minutes)).font(oFont(13.5, .black)).foregroundColor(OC.ink)
    }
    .padding(.top, 8)
  }
}

struct ProgressRing: View {
  let value: Double

  var body: some View {
    ZStack {
      Circle().stroke(Color.white, lineWidth: 7)
      Circle().trim(from: 0, to: min(1, max(0, value)))
        .stroke(OC.blue, style: StrokeStyle(lineWidth: 7, lineCap: .round))
        .rotationEffect(.degrees(-90))
      Text("\(Int((value * 100).rounded()))%").font(oFont(15, .black)).foregroundColor(OC.blue)
    }
    .padding(4)
    .frame(width: 62, height: 62)
    .animation(.easeOut(duration: 1.2), value: value)
  }
}

@available(iOS 16.0, *)
struct LiveTag: View {
  var body: some View {
    HStack(spacing: 4) {
      Looping(fps: 30) { t in
        Circle().fill(OC.green.opacity(0.4 + 0.6 * (0.5 + 0.5 * sin(t * 4))))
      }
      .frame(width: 6, height: 6)
      Text("Live").font(oFont(11, .black)).foregroundColor(OC.green)
    }
    .padding(.horizontal, 6)
    .padding(.vertical, 2)
    .background(RoundedRectangle(cornerRadius: 8).fill(OC.green.opacity(0.12)))
  }
}

/// A coloured card with a big faint icon drifting in the corner.
@available(iOS 16.0, *)
struct GradientCard<Content: View>: View {
  let colors: [Color]
  let icon: String
  @ViewBuilder let content: () -> Content

  var body: some View {
    content()
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .padding(EdgeInsets(top: 16, leading: 16, bottom: 14, trailing: 14))
      .background(
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
          .overlay(alignment: .topTrailing) {
            Looping(fps: 20) { t in
              Image(systemName: icon)
                .font(.system(size: 78, weight: .bold))
                .foregroundColor(.white.opacity(0.16))
                .rotationEffect(.radians(-0.3 + sin(t * 0.8) * 0.08))
            }
            .frame(width: 100, height: 100)
            .offset(x: 18, y: -14)
          }
          .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
      )
  }
}

@available(iOS 16.0, *)
struct UrgesCard: View {
  let u: HomeSnap.Urges

  var body: some View {
    GradientCard(colors: [Color(argb: 0xFFFF7A59), Color(argb: 0xFFF43F5E)], icon: "hand.raised.fill") {
      VStack(alignment: .leading, spacing: 0) {
        Text("Urges blocked").font(oFont(12.5, .black)).foregroundColor(.white.opacity(0.85))
        Text("\(u.count)").font(oFont(34, .black)).foregroundColor(.white).padding(.top, 4)
          .modifier(NumericText(value: Double(u.count)))
        Text(u.count == 1 ? "time you reached\nfor an app" : "times Oru stopped\na scroll")
          .font(oFont(11.5, .bold)).foregroundColor(.white.opacity(0.9))
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 12)
        if let top = u.top {
          HStack(spacing: 6) {
            AppIconView(app: top.app, size: 22)
            Text("\(top.name) ×\(top.count)").font(oFont(11.5, .black)).foregroundColor(.white).lineLimit(1)
          }
          .padding(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 10))
          .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.2)))
        } else {
          Text("None yet").font(oFont(11.5)).foregroundColor(.white)
        }
      }
    }
  }
}

@available(iOS 16.0, *)
struct ScreenTimeCard: View {
  let allowed: Bool

  var body: some View {
    GradientCard(colors: [Color(argb: 0xFF6AAEFF), Color(argb: 0xFF3D8FF5)], icon: "iphone") {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 0) {
          Text("Screen time").font(oFont(12.5, .black))
          Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
        }
        .foregroundColor(.white.opacity(0.85))
        if allowed {
          // Apple's report extension draws the number and bars.
          ScreenTimeCardView().frame(height: 96)
        } else {
          Text("Allow Screen Time in settings to see it here")
            .font(oFont(11.5, .bold)).foregroundColor(.white.opacity(0.9))
            .frame(height: 96, alignment: .topLeading)
        }
      }
    }
  }
}

// MARK: - Shield cards

@available(iOS 16.0, *)
struct ShieldCardView: View {
  @EnvironmentObject var model: OruvHomeModel
  let sh: HomeSnap.ShieldItem

  var body: some View {
    let color = Color(argb: sh.color)
    let sub = sh.on ? Color.white.opacity(0.85) : OC.inkSoft
    Button { model.send("shieldEdit", ["id": sh.id]) } label: {
      HStack(alignment: .center, spacing: 0) {
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: 6) {
            Circle().fill(sh.on ? Color.white : color).frame(width: 9, height: 9)
            Text(sh.time).font(oFont(11, .black)).foregroundColor(sub)
          }
          Text(sh.name).font(oFont(19)).foregroundColor(sh.on ? .white : OC.ink).padding(.top, 2).lineLimit(1)
          Text(sh.days).font(oFont(11.5, .bold)).foregroundColor(sub)
          Spacer(minLength: 0)
          if sh.empty {
            HStack(spacing: 4) {
              Image(systemName: "plus.circle").font(.system(size: 13, weight: .bold))
              Text("Choose apps to turn it on").font(oFont(11.5, .black))
            }
            .foregroundColor(OC.blue)
          } else {
            HStack(spacing: 6) {
              AppStackView(apps: sh.apps, extra: sh.extra, size: 22, ring: sh.on ? color : Color(argb: 0xFFF1F4F8))
              Image(systemName: "pencil").font(.system(size: 12, weight: .bold)).foregroundColor(sub)
              Text("Edit").font(oFont(11.5, .black)).foregroundColor(sh.on ? .white : OC.inkSoft)
            }
          }
        }
        Spacer(minLength: 62)
      }
      .padding(EdgeInsets(top: 16, leading: 18, bottom: 14, trailing: 16))
      .frame(height: 116)
      .background(
        // Oru is taller than the card: an overlay keeps him from making the
        // background bigger (which made cards overlap).
        RoundedRectangle(cornerRadius: 22, style: .continuous)
          .fill(sh.on ? color : Color(argb: 0xFFF1F4F8))
          .overlay(alignment: .bottomTrailing) {
            MascotView(pose: MascotPose(rawValue: sh.pose) ?? .idle, face: MascotFace(rawValue: sh.face) ?? .happy)
              .frame(width: 120, height: 130)
              .opacity(sh.on ? 1 : 0.35)
              .offset(x: -64, y: 46)
          }
          .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
      )
      .contentShape(Rectangle())
      .animation(.easeInOut(duration: 0.35), value: sh.on)
    }
    .buttonStyle(PressStyle(scale: 0.97))
    // Switched on but not blocking right now: faded, so the running one
    // stands out.
    .opacity(sh.on && !sh.running ? 0.5 : 1)
    .animation(.easeInOut(duration: 0.35), value: sh.running)
    // The switch sits beside the card's button, not inside it, so each tap
    // has one clear owner.
    .overlay(alignment: .trailing) {
      Button { model.send("shieldToggle", ["id": sh.id]) } label: { OSwitch(on: sh.on).padding(8) }
        .buttonStyle(PressStyle())
        .padding(.trailing, 8)
    }
  }
}

struct OSwitch: View {
  let on: Bool

  var body: some View {
    Capsule()
      .fill(on ? Color.white.opacity(0.35) : Color(argb: 0xFFD5DCE5))
      .frame(width: 46, height: 28)
      .overlay(
        Circle().fill(Color.white).frame(width: 22, height: 22).padding(3),
        alignment: on ? .trailing : .leading
      )
      .animation(.spring(response: 0.35, dampingFraction: 0.7), value: on)
  }
}

/// Overlapping app icons with rings, and a "+N" chip.
@available(iOS 16.0, *)
struct AppStackView: View {
  let apps: [HomeApp]
  let extra: Int
  let size: CGFloat
  let ring: Color

  var body: some View {
    let step = size * 0.68
    let count = apps.count + (extra > 0 ? 1 : 0)
    ZStack(alignment: .leading) {
      ForEach(Array(apps.enumerated()), id: \.element.id) { i, app in
        AppIconView(app: app, size: size)
          .padding(2)
          .background(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(ring))
          .offset(x: CGFloat(i) * step)
      }
      if extra > 0 {
        Text("+\(extra)")
          .font(.system(size: size * 0.38, weight: .black, design: .rounded))
          .foregroundColor(OC.inkSoft)
          .frame(width: size + 4, height: size + 4)
          .background(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(Color(argb: 0xFFE9EEF5)))
          .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).stroke(ring, lineWidth: 2))
          .offset(x: CGFloat(apps.count) * step)
      }
    }
    .frame(width: count == 0 ? 0 : size + step * CGFloat(count - 1) + 4, height: size + 4, alignment: .leading)
  }
}

// MARK: - Challenge cards

@available(iOS 16.0, *)
struct ChallengeCardView: View {
  @EnvironmentObject var model: OruvHomeModel
  let c: HomeSnap.ChallengeItem

  var body: some View {
    let white70 = Color.white.opacity(0.75)
    Button { model.send("challenge", ["id": c.id]) } label: {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 6) {
          Text(c.finished ? "Completed" : c.started ? "Day \(c.day) of 10" : "10-day challenge")
            .font(oFont(11.5, .black)).foregroundColor(white70)
          if c.started && !c.finished {
            Text("Active").font(oFont(10.5, .black)).foregroundColor(.white)
              .padding(.horizontal, 6).padding(.vertical, 1)
              .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.25)))
          }
        }
        Text(c.title).font(oFont(19, .black)).foregroundColor(.white).padding(.top, 4).lineLimit(2)
        Spacer(minLength: 0)
        if c.started {
          DayDots(days: c.days, finished: c.finished)
        } else {
          Text(c.tagline).font(oFont(12, .bold)).foregroundColor(white70).lineLimit(1)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(EdgeInsets(top: 16, leading: 18, bottom: 14, trailing: 130))
      .frame(height: 118)
      .background(
        Color(argb: c.color)
          .overlay(alignment: .bottomTrailing) {
            MascotView(pose: MascotPose(rawValue: c.pose) ?? .idle, face: MascotFace(rawValue: c.face) ?? .happy)
              .frame(width: 140, height: 150)
              .offset(x: 14, y: 40)
          }
          .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle(scale: 0.97))
  }
}

struct DayDots: View {
  let days: [Bool]
  let finished: Bool
  private let size: CGFloat = 11

  var body: some View {
    HStack(spacing: 4) {
      ForEach(0..<10, id: \.self) { i in
        let current = i == days.count && !finished
        RoundedRectangle(cornerRadius: size)
          .fill(i < days.count && days[i] ? Color.white : Color.white.opacity(0.3))
          .overlay(RoundedRectangle(cornerRadius: size).stroke(current ? Color.white : .clear, lineWidth: 1.5))
          .frame(width: current ? size * 1.8 : size, height: size)
      }
    }
  }
}

#endif
