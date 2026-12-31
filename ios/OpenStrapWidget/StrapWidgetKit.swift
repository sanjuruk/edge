//
//  StrapWidgetKit.swift
//  OpenStrapWidget
//
//  The palette, the snapshot reader and the ring, shared by every widget that
//  renders what the app publishes into the App Group (OpenStrapWidget, the
//  Vitals, Sleep and Overnight widgets). One namespace rather than free
//  functions and `extension Color` statics, because the Live Activity files
//  already own a `Pal` and a `Color.ink` of their own and two of those in one
//  module is a fight nobody wins.
//
//  WHAT THIS SIDE IS ALLOWED TO DECIDE: layout, and nothing else. The numbers,
//  their labels, what they are out of, whether a ring is a reading or
//  calibration progress, and why one is missing all arrive already resolved —
//  see `WidgetService.push` (lib/widget/widget_service.dart), which mirrors
//  `RingTrio` on Home. Rules that used to live here in Swift AND in Kotlin AND
//  in Dart disagreed about the same day; there is one copy now.
//

import WidgetKit
import SwiftUI
import UIKit

enum SW {
  static let appGroup = AppGroup.identifier

  // MARK: - Theme (lib/ui2/theme.dart)

  /// ui2's tokens, resolved for both appearances.
  ///
  /// The accents are `P.mark(accent)`: the dark theme's `P.on(accent)` in both
  /// themes, for arcs and dials only. Numbers are set in ink. Recomputing these
  /// means running `P.on`'s binary search, not eyeballing a hex.
  struct Pal {
    let card, ink, ink2, ink3, track: Color
    /// Readiness tiers, then the two domain accents the other rings carry.
    let good, warn, bad, sleep, move: Color

    static let light = Pal(
      card: c(0xFFFFFF), ink: c(0x0F172A), ink2: c(0x475569),
      ink3: c(0x627188), track: c(0xE2E8F0),
      good: c(0x22C55E), warn: c(0xF87E28), bad: c(0xF07374),
      sleep: c(0x689EF7), move: c(0xA988F7))
    static let dark = Pal(
      card: c(0x151C26), ink: c(0xF1F5F9), ink2: c(0x94A3B8),
      // Lighter than the app's: iOS lights dark widget cards from above.
      ink3: c(0x7F8DA0), track: c(0x434E5F),
      good: c(0x22C55E), warn: c(0xF87E28), bad: c(0xF07374),
      sleep: c(0x689EF7), move: c(0xA988F7))

    /// Both at once, for a widget that follows the phone.
    static let system = Pal(
      card: both(light.card, dark.card), ink: both(light.ink, dark.ink),
      ink2: both(light.ink2, dark.ink2), ink3: both(light.ink3, dark.ink3),
      track: both(light.track, dark.track),
      good: light.good, warn: light.warn, bad: light.bad,
      sleep: light.sleep, move: light.move)
  }

  /// [l] on a light phone, [d] on a dark one.
  static func both(_ l: Color, _ d: Color) -> Color {
    let l = UIColor(l), d = UIColor(d)
    return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? d : l })
  }

  static func c(_ hex: Int) -> Color {
    Color(red: Double((hex >> 16) & 0xFF) / 255,
          green: Double((hex >> 8) & 0xFF) / 255,
          blue: Double(hex & 0xFF) / 255)
  }

  /// The widgets' own choice in the app's settings; `.unspecified` follows the
  /// phone. An app that has not written one yet left its own mode in
  /// `theme_dark`.
  static var look: UIUserInterfaceStyle {
    let d = UserDefaults(suiteName: appGroup)
    switch d?.string(forKey: "theme_widgets") {
    case "light": return .light
    case "dark": return .dark
    case "system": return .unspecified
    default: return d?.object(forKey: "theme_dark") as? Bool ?? false ? .dark : .light
    }
  }

  static var pal: Pal {
    switch look {
    case .light: return .light
    case .dark: return .dark
    default: return .system
    }
  }

  /// Readiness tier → its accent. The CUT-OFFS are not here: Dart publishes
  /// `readiness_tier` (`readinessBand`, home_screen.dart) so the phone, the
  /// widget, the Watch and Siri cannot disagree about what a 65 means.
  static func tierColor(_ tier: Int, _ p: Pal) -> Color {
    switch tier {
    case 3, 2: return p.good
    case 1: return p.warn
    case 0: return p.bad
    default: return p.ink3
    }
  }

  // MARK: - Type (F, lib/ui2/theme.dart)

  /// The numeral ramp. Tabular so a value never jitters its own layout, and SF
  /// Pro Text rather than the rounded face — the app's numbers are not round.
  static func num(_ size: CGFloat) -> Font {
    .system(size: size, weight: .bold).monospacedDigit()
  }
  /// The quiet label beside or under every number.
  static let over = Font.system(size: 12, weight: .medium)
  /// `F.cap` / `F.body`.
  static let cap = Font.system(size: 13)
  static let body = Font.system(size: 15)

  // MARK: - Freshness

  /// How old the snapshot may be before the widget stops presenting it as
  /// today's answer. The app pushes after every derive and on every foreground,
  /// so under normal use this is refreshed each morning; 26 h is one whole
  /// missed wake cycle plus grace for a wandering wake time.
  ///
  /// Kept in step with the same constant on the Watch (WatchMetrics.swift), in
  /// Siri (OpenStrapIntents.swift) and on Android (StrapWidgets.kt) — four
  /// separate build targets, so it cannot be one declaration.
  static let staleAfter: TimeInterval = 26 * 3600

  // MARK: - Snapshot

  /// One home ring as Dart resolved it. `state` is the same four-way split the
  /// phone draws: a reading, calibration progress, or an absence with the
  /// pipeline's own reason attached.
  struct RingData {
    let state: Int      // 0 measured · 1 calibrating · 2 absent
    let value: String   // the number, or the absence IN WORDS — never a dash
    let sub: String     // what it is out of, the band, or the nights banked
    let why: String     // absent rings only
    let frac: Double    // negative = nothing honest to sweep
    /// The sweep split by sleep stage. Empty: one colour.
    var arcs: [StageArc] = []

    var measured: Bool { state == 0 }
    var calibrating: Bool { state == 1 }

    /// Arc and numeral share one colour on the phone, and the colour IS the
    /// signal that this is not a reading.
    func color(_ accent: Color, _ p: Pal) -> Color { measured ? accent : p.ink3 }
  }

  struct Snapshot {
    let hasData: Bool
    let updatedAt: Int          // epoch sec of the last push, 0 = unknown
    var tier: Int               // -1 not scored · 0 rest · 1 easy · 2 steady · 3 good
    // Blanked by [dated] once their day is over, down to [overnightWhy].
    var recovery: RingData
    var strain: RingData
    var sleep: RingData
    var hrv, hrvBaseline, rhr, efficiency: Int  // -1 = none
    /// Why the overnight figures are missing, when they are held over from a
    /// night that is not today's. "" when they are today's own.
    var overnightWhy: String
    /// The band's battery, the last sync, the target, steps and the alarm.
    var more = More()

    /// Has any ring at all been published? False for a snapshot written by an
    /// app version older than the rings — every value would be the empty
    /// string, which draws three circles with nothing in them. It heals on the
    /// first push (the app publishes on every foreground), and until then the
    /// no-data state is the honest picture.
    var usable: Bool {
      !recovery.value.isEmpty || !strain.value.isEmpty || !sleep.value.isEmpty
    }

    static let placeholder = Snapshot(
      hasData: true, updatedAt: Int(Date().timeIntervalSince1970), tier: 3,
      recovery: RingData(state: 0, value: "72", sub: "Good to go", why: "", frac: 0.72),
      strain: RingData(state: 0, value: "12.4", sub: "of 21", why: "", frac: 12.4 / 21),
      sleep: RingData(state: 0, value: "7h 17m", sub: "of 7h 45m", why: "", frac: 437.0 / 465,
                      arcs: StageArc.sample),
      hrv: 62, hrvBaseline: 58, rhr: 54, efficiency: 91,
      overnightWhy: "", more: .placeholder)
  }

  static func ring(_ d: UserDefaults?, _ key: String) -> RingData {
    RingData(
      state: d?.object(forKey: "ring_\(key)_state") as? Int ?? 2,
      value: d?.string(forKey: "ring_\(key)_value") ?? "",
      sub: d?.string(forKey: "ring_\(key)_sub") ?? "",
      why: d?.string(forKey: "ring_\(key)_why") ?? "",
      frac: d?.object(forKey: "ring_\(key)_frac") as? Double ?? -1,
      arcs: stageArcs(d?.string(forKey: "ring_\(key)_stages") ?? ""))
  }

  static func read() -> Snapshot {
    let d = UserDefaults(suiteName: appGroup)
    func i(_ k: String) -> Int { d?.object(forKey: k) as? Int ?? -1 }
    return Snapshot(
      hasData: d?.bool(forKey: "has_data") ?? false,
      updatedAt: d?.object(forKey: "updated_at") as? Int ?? 0,
      tier: i("readiness_tier"),
      recovery: ring(d, "recovery"), strain: ring(d, "strain"), sleep: ring(d, "sleep"),
      hrv: i("hrv"), hrvBaseline: i("hrv_baseline"), rhr: i("rhr"),
      efficiency: i("sleep_efficiency"),
      overnightWhy: d?.string(forKey: "overnight_why") ?? "", more: More.read(d))
  }

  /// Is [s] still today's answer AS OF [date]?
  ///
  /// `has_data` alone is not enough and never was: it is frozen the moment Dart
  /// writes it, so a phone that has not synced for a week keeps a week-old
  /// readiness on the home screen looking exactly like this morning's. Measured
  /// against the ENTRY's date rather than `Date()` so WidgetKit can render the
  /// flip from a timeline entry it already holds. An unknown timestamp is not a
  /// claim of staleness (matching `WidgetService.isStale`).
  static func fresh(_ s: Snapshot, at date: Date) -> Bool {
    guard s.hasData, s.usable else { return false }
    guard s.updatedAt > 0 else { return true }
    return date.timeIntervalSince1970 - Double(s.updatedAt) < staleAfter
  }

  /// Is [date] past the local day [s] was written on?
  private static func over(_ s: Snapshot, _ date: Date) -> Bool {
    s.updatedAt > 0 && !Calendar.current.isDate(
      Date(timeIntervalSince1970: Double(s.updatedAt)), inSameDayAs: date)
  }

  /// A ring once its day is over: what the app says before a new night has
  /// arrived (`next_*`, WidgetService.push). One that Vitals only hides stays
  /// without a word.
  private static func gone(_ value: String, why: Bool = true) -> RingData {
    let d = UserDefaults(suiteName: appGroup)
    return RingData(state: 2, value: value, sub: "",
                    why: why && !value.isEmpty ? d?.string(forKey: "next_why") ?? "" : "", frac: -1)
  }

  /// [s] as drawn at [date]. Past local midnight its night, its strain and its
  /// advice are yesterday's. One written by an app too old to publish the
  /// `next_*` words has no ring left, and reads as no data.
  static func dated(_ s: Snapshot, at date: Date) -> Snapshot {
    guard over(s, date) else { return s }
    let d = UserDefaults(suiteName: appGroup)
    var out = s
    out.tier = -1
    out.recovery = gone(d?.string(forKey: "next_recovery") ?? "")
    out.strain = gone(d?.string(forKey: "next_strain") ?? "", why: false)
    out.sleep = gone(d?.string(forKey: "next_sleep") ?? "")
    out.hrv = -1
    out.hrvBaseline = -1
    out.rhr = -1
    out.efficiency = -1
    out.overnightWhy = d?.string(forKey: "next_why") ?? ""
    // The target and the steps are that day's too.
    out.more.aim = -1
    out.more.aimLabel = ""
    out.more.aimValue = ""
    out.more.steps = ""
    out.more.stepsSub = ""
    out.more.stepsFrac = -1
    return out
  }

  /// The Vitals widget's readings beside [s], as drawn at [date].
  static func dated(_ v: Vitals, _ s: Snapshot, at date: Date) -> Vitals {
    guard over(s, date) else { return v }
    let none = gone(notMeasured)
    return Vitals(rhr: none, hrv: none, rhrGauge: .plain, hrvGauge: .plain, rhrZ: 0, hrvZ: 0,
                  rhrDashes: 0, hrvDashes: 0, sleepArcs: [], sleepTileSub: "",
                  sleepTileFrac: -1, sleepTileDashes: 0)
  }

  /// The instant [s] stops being today's answer, or nil if it already is not.
  static func stalenessDeadline(_ s: Snapshot, after date: Date) -> Date? {
    guard s.hasData, s.updatedAt > 0 else { return nil }
    let at = Date(timeIntervalSince1970: Double(s.updatedAt) + staleAfter)
    return at > date ? at : nil
  }

  /// The one timeline policy all three snapshot widgets share: now, the moment
  /// the snapshot goes stale (so the honest empty state appears with no process
  /// wake and no budget spent), and an hourly re-read as belt and braces.
  static func timeline<E: TimelineEntry>(
    _ s: Snapshot, _ now: Date, _ make: (Date) -> E
  ) -> Timeline<E> {
    var dates = [now]
    if let deadline = stalenessDeadline(s, after: now) { dates.append(deadline) }
    // Local midnight, where the day's numbers end.
    if let midnight = Calendar.current.date(
      byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) {
      dates.append(midnight)
    }
    let entries = dates.sorted().map(make)
    let next = Calendar.current.date(byAdding: .hour, value: 1, to: now)
      ?? now.addingTimeInterval(3600)
    return Timeline(entries: entries, policy: .after(next))
  }

  // MARK: - Views

  /// The hue a run starts at, in degrees: `_startHue` in ring_bar.dart.
  static func startHue(_ h: Double) -> Double {
    switch h {
    case ..<12, 330...: return (h + 345).truncatingRemainder(dividingBy: 360)
    case ..<70: return h + 14
    case ..<160: return max(70, h - 70)
    case ..<190: return h - 28
    case ..<245: return h - 18
    default: return h + 24
    }
  }

  /// `ringShade` (lib/ui2/ring_bar.dart): [c] at [x] of the way along an arc. It
  /// starts at a neighbouring hue and ends deeper; with [run] false only the
  /// shade moves.
  static func ringShade(_ c: Color, _ x: Double, _ depth: Double, run: Bool = true) -> Color {
    guard look == .unspecified else { return shade(UIColor(c), x, depth, run) }
    let ui = UIColor(c)
    return Color(uiColor: UIColor { UIColor(shade(ui.resolvedColor(with: $0), x, depth, run)) })
  }

  private static func shade(_ ui: UIColor, _ x: Double, _ depth: Double, _ run: Bool) -> Color {
    let to = min(max(x, 0), 1)
    let at = (to < 0.6 ? to / 0.6 - 1 : (to - 0.6) / 0.4) * depth
    var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
    guard ui.getHue(&h, saturation: &s, brightness: &v, alpha: &a) else { return Color(uiColor: ui) }
    if at > 0 {
      return Color(hue: Double(h), saturation: min(Double(s) * (1 + 0.25 * at), 1),
                   brightness: Double(v) * (1 - 0.16 * at)).opacity(Double(a))
    }
    let turn = run && s >= 0.35
    let start = turn
      ? UIColor(hue: CGFloat(startHue(Double(h) * 360) / 360), saturation: max(0.45, s * 0.8),
                brightness: v + (1 - v) * 0.7, alpha: 1)
      : UIColor(red: 1, green: 1, blue: 1, alpha: 1)
    let part = turn ? -at : -0.25 * at
    var r0: CGFloat = 0, g0: CGFloat = 0, b0: CGFloat = 0
    var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0
    guard ui.getRed(&r0, green: &g0, blue: &b0, alpha: nil),
          start.getRed(&r1, green: &g1, blue: &b1, alpha: nil) else { return Color(uiColor: ui) }
    func mix(_ p: CGFloat, _ q: CGFloat) -> Double { Double(p) + Double(q - p) * part }
    return Color(red: mix(r0, r1), green: mix(g0, g1), blue: mix(b0, b1)).opacity(Double(a))
  }

  /// A round-ended arc on the frame edge whose colour runs by `ringShade`.
  /// The ends are drawn on their own, so a full ring shows where it stops. One
  /// flat colour where the system recolours the widget or Increase Contrast is
  /// on.
  struct ShadedArc: View {
    let color: Color
    let from: Double
    let to: Double
    let line: CGFloat
    var depth: Double = 1
    /// Starts at a neighbouring hue; false where the colour itself is read.
    var run = true
    /// The shade at each end; equal for a bead that is one step of a longer run.
    var x0: Double = 0
    var x1: Double = 1
    /// False where another arc's end lies over this one's start.
    var startCap = true
    /// Shaded from top to bottom instead: a gauge has no start or end.
    var down = false
    /// Where trim 0 sits, in degrees clockwise from 3 o'clock.
    var turn: Double = -90

    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorSchemeContrast) private var contrast

    private func shade(_ x: Double) -> Color {
      mode == .fullColor && contrast != .increased ? SW.ringShade(color, x, depth, run: run) : color
    }

    private func end(_ at: Double, _ x: Double) -> some View {
      Circle()
        .trim(from: max(at - 0.0001, 0), to: max(at, 0.0001))
        .stroke(shade(x), style: StrokeStyle(lineWidth: line, lineCap: .round))
    }

    var body: some View {
      if down {
        Circle()
          .trim(from: from, to: to)
          .rotation(.degrees(turn))
          .stroke(LinearGradient(colors: [shade(0), shade(1)],
                                 startPoint: .top, endPoint: .bottom),
                  style: StrokeStyle(lineWidth: line, lineCap: .round))
      } else {
        let stops = (0...8).map { i -> Gradient.Stop in
          let t = Double(i) / 8
          return Gradient.Stop(color: shade(x0 + (x1 - x0) * t), location: from + (to - from) * t)
        }
        let paint = AngularGradient(gradient: Gradient(stops: stops), center: .center)
        let style = StrokeStyle(lineWidth: line, lineCap: .butt)
        ZStack {
          if startCap { end(from, x0) }
          Circle().trim(from: from, to: to).stroke(paint, style: style)
          end(to, x1)
          // The band again over the inner half of the end, which would show as
          // a dot. Never the first half: a full ring's end lies over its start.
          Circle().trim(from: max(from, to - 0.5), to: to).stroke(paint, style: style)
        }
        .rotationEffect(.degrees(turn))
      }
    }
  }

  /// The unfilled ring. A tinted or clear home screen draws every colour as
  /// one, so there the track is told from the arc by its strength.
  struct Track: View {
    let line: CGFloat
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
      Circle().stroke(mode == .fullColor ? SW.pal.track : Color.white.opacity(0.22),
                      lineWidth: line)
    }
  }

  /// Track circle + progress arc from 12 o'clock, round caps.
  struct Ring: View {
    let frac: Double
    let color: Color
    var lineWidth: CGFloat = 8

    var body: some View {
      let p = SW.pal
      ZStack {
        Track(line: lineWidth)
        if frac > 0 {
          // A short arc has no room for the whole run of shades.
          ShadedArc(color: color, from: 0, to: min(frac, 1), line: lineWidth,
                    depth: min(1, frac / 0.2))
        }
      }
    }
  }

  /// The ring as Home draws it: the number inside, its name under it. With no
  /// reading the icon takes the middle and the word goes under the name.
  struct NumberDial: View {
    let label: String
    let r: RingData
    let symbol: String
    let accent: Color
    var size: CGFloat = 78
    var line: CGFloat = 7

    /// A score still settling is a number too, drawn grey over its word.
    private var numeral: Bool { r.value.first?.isNumber ?? false }

    var body: some View {
      let p = SW.pal
      VStack(spacing: 3) {
        ZStack {
          RingArcs(r: r, color: r.color(accent, p), line: line)
            .padding(line / 2)
          if numeral {
            let lines = SW.ringLines(r.value)
            Text(lines.joined(separator: "\n"))
              .font(SW.num(size * (lines.count > 1 ? 0.18 : 0.27)))
              .foregroundStyle(r.measured ? p.ink : p.ink3)
              .multilineTextAlignment(.center)
              .lineLimit(lines.count).minimumScaleFactor(0.5)
              .padding(.horizontal, line + 5)
          } else {
            Image(systemName: symbol)
              .font(.system(size: size * 0.26, weight: .medium)).foregroundStyle(p.ink3)
          }
        }
        .frame(width: size, height: size)
        Text(label).font(SW.over).foregroundStyle(p.ink2).lineLimit(1)
        if !r.measured {
          Text(r.calibrating && !r.sub.isEmpty ? r.sub : r.value)
            .font(.system(size: 12)).foregroundStyle(p.ink3)
            .lineLimit(1).minimumScaleFactor(0.7)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(label)
      .accessibilityValue([r.value, r.sub, r.why].filter { !$0.isEmpty }.joined(separator: ", "))
    }
  }

  /// The small dial: the arc with the ring's ICON at its centre, for a row
  /// that sets the number beside it.
  struct Dial: View {
    let r: RingData
    let symbol: String
    let accent: Color
    var size: CGFloat = 56
    var line: CGFloat = 7

    var body: some View {
      let p = SW.pal
      let tint = r.color(accent, p)
      ZStack {
        RingArcs(r: r, color: tint, line: line)
        Image(systemName: symbol)
          .font(.system(size: size * 0.32, weight: .medium))
          .foregroundStyle(tint)
      }
      .frame(width: size, height: size)
    }
  }

  /// Label over, value under, what-it-is-out-of under that. An absence takes
  /// the SENTENCE weight rather than the numeral one, because it is a sentence:
  /// "No sleep" set in 24pt bold would read as a score.
  struct RingText: View {
    let label: String
    let r: RingData
    let accent: Color
    var align: HorizontalAlignment = .center
    var valueSize: CGFloat = 22
    var showSub: Bool = true

    var body: some View {
      let p = SW.pal
      VStack(alignment: align, spacing: 1) {
        Text(label).font(SW.over).foregroundStyle(p.ink2)
          .lineLimit(1).minimumScaleFactor(0.8)
        Text(r.value)
          // One size for the words beside the small dials: at 15 only some fit.
          .font(r.measured ? SW.num(valueSize) : (showSub ? SW.body : SW.cap))
          .foregroundStyle(r.measured ? p.ink : p.ink2)
          .lineLimit(1).minimumScaleFactor(0.65)
        if showSub && !r.sub.isEmpty {
          Text(r.sub).font(SW.cap).foregroundStyle(p.ink3)
            .lineLimit(1).minimumScaleFactor(0.7)
        }
      }
      .multilineTextAlignment(align == .leading ? .leading : .center)
    }
  }

  /// WHY a ring is empty. The row Home puts under the trio, at the size a
  /// widget can afford: what is missing, and the reason the pipeline gave.
  /// Never a reason invented here.
  struct GapRow: View {
    let label: String
    let symbol: String
    let why: String

    var body: some View {
      let p = SW.pal
      HStack(alignment: .top, spacing: 6) {
        Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(p.ink3)
        // Interpolated rather than concatenated: `Text + Text` is deprecated,
        // and a nested Text keeps the label's weight without a second view.
        Text("\(Text(label).fontWeight(.semibold).foregroundColor(p.ink2)) · \(why)")
          .font(.system(size: 11))
          .foregroundStyle(p.ink3)
      }
      .lineLimit(2)
    }
  }

  // MARK: - Vitals (Home's Vitals only tile: Resting HR · HRV · Sleep)

  /// How Dart says to draw a resting HR or HRV dial (`ring_<key>_gauge`):
  /// none (the plain arc), or Home's baseline gauge, two- or one-sided.
  enum GaugeKind: Int { case plain = 0, twoSided = 1, oneSided = 2 }

  /// One stage of the sleep ring: its colour and its share of a lap.
  struct StageArc {
    let color: Color
    let fraction: Double

    /// The gallery's night: deep, light, REM, awake, in Home's colours.
    static let sample = [StageArc(color: c(0x4C66EE), fraction: 0.18),
                         StageArc(color: c(0x4E9CF8), fraction: 0.5),
                         StageArc(color: c(0x74D4F2), fraction: 0.2),
                         StageArc(color: c(0xFFB199), fraction: 0.06)]
  }

  /// What the Vitals widget reads on top of the shared snapshot. Published by
  /// `WidgetService.push` beside the score rings on every push, so the widget
  /// works whatever the app's Vitals only setting is.
  struct Vitals {
    let rhr, hrv: RingData
    let rhrGauge, hrvGauge: GaugeKind
    let rhrZ, hrvZ: Double
    /// One bead per night the usual range needs, while it is learning; 0 after.
    let rhrDashes, hrvDashes: Int
    /// Empty when the night has no stage split: the plain sleep arc then.
    let sleepArcs: [StageArc]
    /// Home's Vitals only wording under the sleep number ("99% of 7h 12m
    /// avg"), against your average time asleep; "" falls back to the ring's
    /// own sub.
    let sleepTileSub: String
    /// The sleep ring's sweep against that average (`ring_sleep_frac` is the
    /// need's when the app's Vitals only setting is off), and one bead per
    /// night the average still needs; 0 once it has them.
    let sleepTileFrac: Double
    let sleepTileDashes: Int

    static let placeholder = Vitals(
      rhr: RingData(state: 0, value: "54 bpm", sub: "Normal for you", why: "", frac: -1),
      hrv: RingData(state: 0, value: "62 ms", sub: "Normal for you", why: "", frac: -1),
      rhrGauge: .oneSided, hrvGauge: .twoSided, rhrZ: -0.2, hrvZ: 0.3,
      rhrDashes: 0, hrvDashes: 0,
      sleepArcs: StageArc.sample,
      sleepTileSub: "94% of 7h 45m avg", sleepTileFrac: 0.94, sleepTileDashes: 0)
  }

  /// Settings › Vitals only, as the app last published it (`vitals_only`).
  /// On, no score is published and the main widget draws the vitals face.
  static var vitalsOnly: Bool {
    UserDefaults(suiteName: appGroup)?.object(forKey: "vitals_only") as? Bool ?? false
  }

  static func readVitals() -> Vitals {
    let d = UserDefaults(suiteName: appGroup)
    func i(_ k: String) -> Int { d?.object(forKey: k) as? Int ?? 0 }
    func z(_ k: String) -> Double { d?.object(forKey: k) as? Double ?? 0 }
    return Vitals(
      rhr: ring(d, "rhr"), hrv: ring(d, "hrv"),
      rhrGauge: GaugeKind(rawValue: i("ring_rhr_gauge")) ?? .plain,
      hrvGauge: GaugeKind(rawValue: i("ring_hrv_gauge")) ?? .plain,
      rhrZ: z("ring_rhr_z"), hrvZ: z("ring_hrv_z"),
      rhrDashes: i("ring_rhr_dashes"), hrvDashes: i("ring_hrv_dashes"),
      sleepArcs: stageArcs(d?.string(forKey: "ring_sleep_arcs") ?? ""),
      sleepTileSub: d?.string(forKey: "ring_sleep_tile_sub") ?? "",
      sleepTileFrac: d?.object(forKey: "ring_sleep_tile_frac") as? Double ?? -1,
      sleepTileDashes: i("ring_sleep_tile_dashes"))
  }

  /// `ring_sleep_arcs` or `ring_sleep_stages` ("lightARGB,darkARGB,fraction;…")
  /// for the widgets' theme.
  /// The colours are Home's (`Hypnogram.cols`), solved in Dart for each theme;
  /// nothing here re-derives a stage colour. Empty when missing or malformed.
  static func stageArcs(_ raw: String) -> [StageArc] {
    guard !raw.isEmpty else { return [] }
    let look = look
    var out: [StageArc] = []
    for part in raw.split(separator: ";") {
      let f = part.split(separator: ",")
      guard f.count == 3, let l = UInt32(f[0]), let d = UInt32(f[1]), let frac = Double(f[2])
      else { return [] }
      let day = c(Int(l & 0xFFFFFF)), night = c(Int(d & 0xFFFFFF))
      out.append(StageArc(color: look == .light ? day : look == .dark ? night : both(day, night),
                          fraction: frac))
    }
    return out
  }

  /// Home's `BaselineGauge` (lib/ui2/baseline_gauge.dart): a 300 degree
  /// band of zones with the gap at the bottom, z = ±3 at the ends, z = 0 at the
  /// top, and a dot at today's z. The range numbers Home writes inside the arc
  /// are left out: Home only draws them from a 30 pt radius, and a widget dial
  /// is smaller.
  struct GaugeDial: View {
    let z: Double
    let twoSided: Bool
    let symbol: String
    let iconColor: Color
    var size: CGFloat = 48
    var line: CGFloat = 7

    /// Trim position (0…1 of a full circle, starting at 7 o'clock) for [z].
    private static func at(_ z: Double) -> Double {
      (min(max(z, -3), 3) + 3) / 6 * (300.0 / 360)
    }

    /// The zones, as (from z, to z, colour), `gaugeZones` in drawing order:
    /// outermost first, usual last, so each piece's round end lies over the
    /// next piece out and points to the gap. One-sided runs good from the
    /// far left up to the top of usual.
    private static func zones(_ twoSided: Bool, _ p: Pal) -> [(Double, Double, Color)] {
      var out: [(Double, Double, Color)] = []
      if twoSided { out.append((-3, -2, p.bad)) }
      out.append((2, 3, p.bad))
      if twoSided { out.append((-2, -1, p.warn)) }
      out.append((1, 2, p.warn))
      out.append(twoSided ? (-1, 1, p.good) : (-3, 1, p.good))
      return out
    }

    /// `gaugeColor`: good within usual, warn to |z| = 2, bad beyond.
    /// One-sided: below usual is always good.
    private func dotColor(_ p: Pal) -> Color {
      if !twoSided && z < 0 { return p.good }
      let a = abs(z)
      return a <= 1 ? p.good : (a <= 2 ? p.warn : p.bad)
    }

    var body: some View {
      let p = SW.pal
      // The arc's centre line sits on the frame edge, as `Ring` draws it.
      let r = size / 2
      let zones = Self.zones(twoSided, p)
      // The dot, on the arc's centre line: 0 degrees is 3 o'clock, z = 0 is
      // the top (-90), each z is 50 degrees.
      let angle = (-90 + min(max(z, -3), 3) / 3 * 150) * .pi / 180
      ZStack {
        ForEach(Array(zones.enumerated()), id: \.offset) { _, zone in
          // trim 0 at 7 o'clock, the arc's start
          ShadedArc(color: zone.2, from: Self.at(zone.0), to: Self.at(zone.1), line: line,
                    depth: 0.5, run: false, down: true, turn: 120)
        }
        ZStack {
          Circle().fill(p.card).frame(width: line * 2.1, height: line * 2.1)
          Circle().fill(dotColor(p)).frame(width: line * 1.6, height: line * 1.6)
          Circle().fill(p.card).frame(width: line * 0.8, height: line * 0.8)
        }
        .offset(x: r * cos(angle), y: r * sin(angle))
        Image(systemName: symbol)
          .font(.system(size: size * 0.32, weight: .medium))
          .foregroundStyle(iconColor)
      }
      .frame(width: size, height: size)
    }
  }

  /// Home's `DashedRing`: [segments] beads from 12 o'clock, the first
  /// [frac] of them lit — "6 of 14 nights" is 14 beads with 6 lit.
  struct BeadDial: View {
    let frac: Double
    let segments: Int
    let color: Color
    let symbol: String
    var size: CGFloat = 48
    var line: CGFloat = 7

    var body: some View {
      let p = SW.pal
      let lit = Int((Double(segments) * min(max(frac, 0), 1)).rounded())
      let gap = 1.0 / Double(max(segments, 1))
      ZStack {
        ForEach(0..<max(segments, 1), id: \.self) { i in
          let x = lit < 2 ? 0.5 : Double(i) / Double(lit - 1)
          ShadedArc(color: i < lit ? color : p.track, from: gap * Double(i),
                    to: gap * Double(i) + gap * 0.3, line: line,
                    depth: i < lit ? 0.5 : 0, run: false, x0: x, x1: x)
        }
        Image(systemName: symbol)
          .font(.system(size: size * 0.32, weight: .medium))
          .foregroundStyle(color)
      }
      .frame(width: size, height: size)
    }
  }

  /// Home's `StageRing` on one lap: the track, then each stage's share of the
  /// sweep from 12 o'clock with round caps, each stage's end laid over the
  /// next one's start. Against your average the arcs arrive already scaled
  /// to one lap (SleepRingModel.oneLap), every stage in proportion; the clamp in
  /// `spans` is a guard, not the cap (the text keeps the real percentage).
  struct StageDial: View {
    let arcs: [StageArc]
    let symbol: String
    let iconColor: Color
    var size: CGFloat = 48
    var line: CGFloat = 7

    var body: some View {
      ZStack {
        StageRing(arcs: arcs, line: line)
        Image(systemName: symbol)
          .font(.system(size: size * 0.32, weight: .medium))
          .foregroundStyle(iconColor)
      }
      .frame(width: size, height: size)
    }
  }

  /// [r]'s arc: split by stage where Dart published one, else one colour.
  struct RingArcs: View {
    let r: RingData
    let color: Color
    let line: CGFloat

    var body: some View {
      if r.measured && !r.arcs.isEmpty {
        StageRing(arcs: r.arcs, line: line)
      } else {
        Ring(frac: r.frac, color: color, lineWidth: line)
      }
    }
  }

  /// The track, then each stage's share of the sweep from 12 o'clock.
  struct StageRing: View {
    let arcs: [StageArc]
    let line: CGFloat

    private var spans: [(Color, Double, Double)] {
      var at = 0.0
      var out: [(Color, Double, Double)] = []
      for a in arcs where at < 1 {
        let end = min(at + max(a.fraction, 0), 1)
        if end > at { out.append((a.color, at, end)) }
        at = end
      }
      return out
    }

    /// More than one stage, over a full lap.
    private var closed: Bool { spans.count > 1 && (spans.last?.2 ?? 0) > 0.999 }

    /// Half the run of a one-colour ring: here the colour is the stage.
    private var depth: Double {
      (spans.count == 1 ? 1 : 0.5) * min(1, (spans.last?.2 ?? 0) / 0.2)
    }

    var body: some View {
      ZStack {
        Track(line: line)
        // Last stage first, so each earlier stage's end cap sits on top.
        ForEach(Array(spans.reversed().enumerated()), id: \.offset) { _, s in
          ShadedArc(color: s.0, from: s.1, to: s.2, line: line, depth: depth,
                    run: spans.count == 1, startCap: !(closed && s.1 == 0))
        }
        // A full lap ends over its own start, as Home's does: the half of the
        // round end that is past 12 o'clock.
        if closed, let s = spans.last {
          ShadedArc(color: s.0, from: 0.9999, to: 1, line: line, depth: depth,
                    run: false, x0: 1)
            .mask {
              HStack(spacing: 0) { Color.clear; Rectangle() }.padding(-line)
            }
        }
      }
    }
  }

  /// `has_data` is false, or the snapshot has aged past [staleAfter]. Say that;
  /// do not render last week's readiness at full confidence.
  struct NoData: View {
    @Environment(\.widgetFamily) var family

    var body: some View {
      let p = SW.pal
      switch family {
      case .accessoryCircular:
        Image(systemName: "bolt.heart").font(.system(size: 18)).widgetAccentable()
      case .accessoryRectangular:
        VStack(alignment: .leading, spacing: 2) {
          Text("No recent data").font(.system(size: 13, weight: .bold)).widgetAccentable()
          Text("Open OpenStrap and sync your band.")
            .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
        }
      case .accessoryInline:
        Text("OpenStrap · no recent data")
      default:
        VStack(spacing: 6) {
          Image(systemName: "bolt.heart").font(.system(size: 22)).foregroundStyle(p.ink3)
          Text("No recent data").font(.system(size: 14, weight: .semibold)).foregroundStyle(p.ink)
          Text("Open OpenStrap and sync your band.")
            .font(.system(size: 11)).multilineTextAlignment(.center).foregroundStyle(p.ink3)
        }
        .padding(12)
      }
    }
  }
}

extension View {
  /// Systems families get the app's card surface; accessory families must stay
  /// clear so the lock screen's own material shows through.
  @ViewBuilder func strapBackground(_ family: WidgetFamily) -> some View {
    let system = family == .systemSmall || family == .systemMedium || family == .systemLarge
    containerBackground(system ? SW.pal.card : Color.clear, for: .widget)
  }
}
