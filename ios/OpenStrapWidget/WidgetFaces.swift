//
//  WidgetFaces.swift
//  OpenStrapWidget
//
//  The pieces the home and lock screen faces are built from: a ring with its
//  number, one fact under it, the quiet line with the last sync and the band's
//  battery, a tile, and the two lock screen shapes.
//

import WidgetKit
import SwiftUI

extension SW {
  // MARK: - What stands beside the rings

  /// Published by `WidgetService` next to the rings. Every field has a "nothing
  /// to say" value, and nothing here is drawn for it.
  struct More {
    var battPct = -1            // -1 = never seen the band
    var battCharging = false
    var battAt = 0              // epoch sec of the reading
    var syncedAt = 0            // epoch sec of the newest record, 0 = none
    var syncedToday = "", syncedDated = ""
    var aim = -1.0              // the strain target's place on the ring
    var aimLabel = "", aimValue = ""
    var steps = "", stepsSub = ""
    var stepsFrac = -1.0
    var alarmAt = 0
    var alarmConfirmed = false
    var alarmTime = "", alarmDate = ""

    static let placeholder: More = {
      let now = Int(Date().timeIntervalSince1970)
      return More(battPct: 78, battAt: now, syncedAt: now, syncedToday: "11:06",
                  syncedDated: "11:06", aim: 14.0 / 21, aimLabel: "14", aimValue: "14",
                  steps: "6,240", stepsSub: "78%", stepsFrac: 0.78,
                  alarmAt: now + 36_000, alarmConfirmed: true, alarmTime: "07:00")
    }()

    static func read(_ d: UserDefaults?) -> More {
      func i(_ k: String, _ none: Int) -> Int { d?.object(forKey: k) as? Int ?? none }
      func f(_ k: String) -> Double { d?.object(forKey: k) as? Double ?? -1 }
      func s(_ k: String) -> String { d?.string(forKey: k) ?? "" }
      return More(
        battPct: i("batt_pct", -1), battCharging: d?.bool(forKey: "batt_charging") ?? false,
        battAt: i("batt_at", 0), syncedAt: i("synced_at", 0),
        syncedToday: s("synced_today"), syncedDated: s("synced_dated"),
        aim: f("strain_aim"), aimLabel: s("strain_aim_label"), aimValue: s("strain_aim_value"),
        steps: s("steps_value"), stepsSub: s("steps_sub"), stepsFrac: f("steps_frac"),
        alarmAt: i("alarm_at", 0), alarmConfirmed: d?.bool(forKey: "alarm_confirmed") ?? false,
        alarmTime: s("alarm_time"), alarmDate: s("alarm_date"))
    }

    /// The level, while it is still the band's own (`batteryStaleAfter`).
    func battery(at date: Date) -> Int? {
      guard battPct >= 0, battAt > 0,
            date.timeIntervalSince1970 - Double(battAt) < SW.batteryStaleAfter else { return nil }
      return min(battPct, 100)
    }

    /// "Synced 11:06", with its date once that is no longer today.
    func synced(at date: Date) -> String {
      guard syncedAt > 0 else { return "" }
      let today = Calendar.current.isDate(
        Date(timeIntervalSince1970: Double(syncedAt)), inSameDayAs: date)
      return today ? syncedToday : syncedDated
    }
  }

  /// A battery reading older than this is not the band's level any more.
  static let batteryStaleAfter: TimeInterval = 86_400
  /// Red under this, as on Today (`lowBattery`, home_screen.dart).
  static let batteryLow = 15

  /// A name in the app's own language (`word_*`), or the widget's until the
  /// app has published one.
  static func word(_ key: String, _ fallback: String) -> String {
    let v = UserDefaults(suiteName: appGroup)?.string(forKey: "word_\(key)") ?? ""
    return v.isEmpty ? fallback : v
  }

  static var hrvName: String { word("hrv", "HRV") }
  static var notMeasured: String { word("not_measured", String(localized: "Not measured")) }

  /// The sleep needed, as the app writes hours ("7h 45m"), or nil with none.
  static var needText: String? {
    let v = UserDefaults(suiteName: appGroup)?.string(forKey: "sleep_need_text") ?? ""
    return v.isEmpty ? nil : v
  }

  // MARK: - Tone

  /// A colour that keeps its rank where the system draws everything in one:
  /// quiet text turns fainter instead of greyer.
  struct Tone: ViewModifier {
    let color: Color
    let fade: Double
    @Environment(\.widgetRenderingMode) private var mode
    func body(content: Content) -> some View {
      content.foregroundStyle(mode == .fullColor ? color : Color.white.opacity(fade))
    }
  }

  // MARK: - The ring and its fact

  /// [value] as a ring holds it: "7 Std. 17 Min." is too wide for one line, so
  /// the minutes go under the hours. "7h 17m" stays as it is.
  static func ringLines(_ value: String) -> [String] {
    let words = value.split(separator: " ")
    guard value.count > 7,
          let i = words.indices.last(where: { $0 > 0 && words[$0].first!.isNumber }),
          words[..<i].contains(where: { $0.contains(where: \.isLetter) })
    else { return [value] }
    return [words[..<i].joined(separator: " "), words[i...].joined(separator: " ")]
  }

  /// Today's ring: the number inside, a mark where the target is. With no
  /// number the ring holds its icon.
  struct NumberRing: View {
    let r: RingData
    let symbol: String
    let accent: Color
    var size: CGFloat
    var line: CGFloat
    /// The strain target as a share of the lap; negative for none.
    var aim: Double = -1

    /// A score still settling is a number too, drawn grey.
    private var numeral: Bool { r.value.first?.isNumber ?? false }

    var body: some View {
      let p = SW.pal
      ZStack {
        RingArcs(r: r, color: r.color(accent, p), line: line)
          .padding(line / 2)
          .widgetAccentable()
        if aim >= 0 {
          Capsule().tone(p.ink)
            .frame(width: 2.5, height: line + 3)
            .offset(y: -(size - line) / 2)
            .rotationEffect(.degrees(min(aim, 1) * 360))
        }
        if numeral {
          let lines = SW.ringLines(r.value)
          Text(lines.joined(separator: "\n"))
            .font(SW.num(size * (lines.count > 1 ? 0.18 : r.value.count > 5 ? 0.2 : 0.29)))
            .tone(r.measured ? p.ink : p.ink3, r.measured ? 1 : 0.78)
            .multilineTextAlignment(.center)
            .lineLimit(lines.count).minimumScaleFactor(0.5)
            .padding(.horizontal, line + 4)
        } else {
          Image(systemName: symbol)
            .font(.system(size: size * 0.26, weight: .medium)).tone(p.ink3, 0.78)
        }
      }
      .frame(width: size, height: size)
    }
  }

  /// The one line under a ring's name: what the number is out of, or the word
  /// for a ring that has none.
  static func fact(_ r: RingData, measured: String? = nil) -> String {
    if r.measured { return measured.flatMap { $0.isEmpty ? nil : $0 } ?? r.sub }
    return r.calibrating && !r.sub.isEmpty ? r.sub : r.value
  }

  /// A ring, its name and its fact.
  struct RingColumn: View {
    let name: String
    let fact: String
    let r: RingData
    let symbol: String
    let accent: Color
    var size: CGFloat = 74
    var line: CGFloat = 7
    var aim: Double = -1

    var body: some View {
      let p = SW.pal
      VStack(spacing: 0) {
        NumberRing(r: r, symbol: symbol, accent: accent, size: size, line: line, aim: aim)
        Text(name).font(.system(size: 13, weight: .semibold)).tone(p.ink)
          .padding(.top, 5)
        Text(fact.isEmpty ? " " : fact).font(.system(size: 12)).tone(p.ink3, 0.78)
      }
      .lineLimit(1).minimumScaleFactor(0.7)
      .padding(.horizontal, 2)
      .frame(maxWidth: .infinity)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(name)
      .accessibilityValue([r.value, fact == r.value ? "" : fact, r.why]
        .filter { !$0.isEmpty }.joined(separator: ", "))
    }
  }

  /// A name, its number and its fact over a bar, with the target's mark.
  struct BarRow: View {
    let name: String
    let r: RingData
    let fact: String
    let color: Color
    var aim: Double = -1
    @Environment(\.widgetRenderingMode) private var mode

    @ViewBuilder private func fill(_ width: CGFloat) -> some View {
      if mode == .fullColor, !r.arcs.isEmpty {
        HStack(spacing: 0) {
          ForEach(Array(r.arcs.enumerated()), id: \.offset) { _, a in
            Rectangle().fill(a.color).frame(width: width * a.fraction)
          }
        }
        .clipShape(Capsule())
      } else if mode == .fullColor, r.measured {
        Capsule().fill(LinearGradient(
          colors: [SW.ringShade(color, 0, 1), color, SW.ringShade(color, 1, 1)],
          startPoint: .leading, endPoint: .trailing))
          .frame(width: max(8, width * min(r.frac, 1)))
      } else {
        Capsule().fill(mode == .fullColor ? SW.pal.ink3 : .white)
          .frame(width: max(8, width * min(r.frac, 1)))
      }
    }

    private func line(number: Bool, fact: String) -> some View {
      let p = SW.pal
      return HStack(alignment: .firstTextBaseline, spacing: 5) {
        Text(name).font(.system(size: 13, weight: .medium)).tone(p.ink2, 0.8)
        Spacer(minLength: 4)
        if number {
          Text(r.value).font(SW.num(16)).tone(r.measured ? p.ink : p.ink3, r.measured ? 1 : 0.78)
        }
        if !fact.isEmpty { Text(fact).font(.system(size: 12)).tone(p.ink3, 0.78) }
      }
      .lineLimit(1).minimumScaleFactor(0.7)
    }

    var body: some View {
      let p = SW.pal
      let number = r.value.first?.isNumber ?? false
      VStack(spacing: 4) {
        // A long reading keeps its line; what it is out of goes first.
        ViewThatFits(in: .horizontal) {
          line(number: number, fact: fact)
          line(number: number, fact: number ? "" : fact)
        }
        GeometryReader { g in
          ZStack(alignment: .leading) {
            Capsule().fill(mode == .fullColor ? p.track : Color.white.opacity(0.22))
            if r.frac >= 0 { fill(g.size.width).widgetAccentable() }
            if aim >= 0 {
              Capsule().tone(p.ink).frame(width: 2.5, height: 12)
                .offset(x: g.size.width * min(aim, 1) - 1.25)
            }
          }
        }
        .frame(height: 8)
      }
      .accessibilityElement(children: .combine)
    }
  }

  // MARK: - The quiet line

  static func batterySymbol(_ pct: Int, charging: Bool) -> String {
    if charging { return "battery.100percent.bolt" }
    switch pct {
    case ..<batteryLow: return "battery.0percent"
    case ..<40: return "battery.25percent"
    case ..<65: return "battery.50percent"
    case ..<90: return "battery.75percent"
    default: return "battery.100percent"
    }
  }

  /// The band's battery as Today shows it: a glyph and the percent, red when
  /// low. Nothing at all for a level we do not have or that has aged out.
  struct BatteryMark: View {
    let more: More
    let date: Date

    var body: some View {
      if let pct = more.battery(at: date) {
        let low = pct < SW.batteryLow && !more.battCharging
        HStack(spacing: 4) {
          Image(systemName: SW.batterySymbol(pct, charging: more.battCharging)).font(.system(size: 12))
          Text("\(pct)%").font(.system(size: 12, weight: .medium).monospacedDigit())
        }
        .tone(low ? SW.pal.bad : SW.pal.ink3, low ? 1 : 0.78)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Band Battery"))
        .accessibilityValue("\(pct)%")
      }
    }
  }

  /// The last sync on the left, the battery on the right.
  struct FootLine: View {
    let more: More
    let date: Date
    var body: some View {
      HStack(spacing: 8) {
        Text(more.synced(at: date)).font(.system(size: 12)).tone(SW.pal.ink3, 0.78)
          .lineLimit(1).minimumScaleFactor(0.8)
        Spacer(minLength: 0)
        BatteryMark(more: more, date: date)
      }
      .frame(height: 15)
    }
  }

  // MARK: - Figures

  /// A label over a number: the two facts under a small widget's ring.
  struct Figure: View {
    let label: String
    let value: String
    var unit = ""
    var body: some View {
      let p = SW.pal
      VStack(alignment: .leading, spacing: 1) {
        Text(label).font(.system(size: 11, weight: .medium)).tone(p.ink3, 0.78)
        HStack(alignment: .firstTextBaseline, spacing: 2) {
          Text(value).font(SW.num(15)).tone(p.ink)
          if !unit.isEmpty { Text(unit).font(.system(size: 11)).tone(p.ink3, 0.78) }
        }
      }
      .lineLimit(1).minimumScaleFactor(0.65)
      .accessibilityElement(children: .combine)
    }
  }

  /// One ring over the figures behind it. A ring with no reading gives its
  /// room to the reason instead.
  struct SingleFace: View {
    let name: String
    let r: RingData
    let symbol: String
    let accent: Color
    var aim: Double = -1
    let figures: [Figure]
    /// One centred line where there are no figures.
    var note = ""

    var body: some View {
      let p = SW.pal
      let why = r.measured ? "" : r.why
      VStack(spacing: 8) {
        NumberRing(r: r, symbol: symbol, accent: accent,
                   size: why.isEmpty ? 84 : 56, line: why.isEmpty ? 8 : 6, aim: aim)
        if r.measured && !figures.isEmpty {
          HStack(alignment: .top, spacing: 8) {
            ForEach(Array(figures.enumerated()), id: \.offset) { i, f in
              if i > 0 { Spacer(minLength: 0) }
              f
            }
          }
        } else {
          VStack(spacing: 2) {
            Text(r.measured ? name : (SW.fact(r).isEmpty ? name : SW.fact(r)))
              .font(.system(size: 13, weight: .semibold)).tone(p.ink)
              .lineLimit(1).minimumScaleFactor(0.7)
            // A score still settling already has its word above.
            let below = why.isEmpty ? (r.measured ? note : "") : why
            if !below.isEmpty {
              Text(below).font(.system(size: 11)).tone(p.ink3, 0.78)
                .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.8)
            }
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .accessibilityElement(children: .combine)
      .accessibilityLabel(name)
    }
  }

  /// One figure of the large widget.
  struct Tile: View {
    let symbol: String
    let color: Color
    let name: String
    let value: String
    var unit = ""
    var sub = ""
    var quiet = false

    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
      let p = SW.pal
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 5) {
          Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
            .tone(color).widgetAccentable()
          Text(name).font(.system(size: 12, weight: .medium)).tone(p.ink2, 0.8)
        }
        HStack(alignment: .firstTextBaseline, spacing: 3) {
          Text(value).font(quiet ? SW.body : SW.num(20))
            .tone(quiet ? p.ink2 : p.ink, quiet ? 0.8 : 1)
          if !unit.isEmpty { Text(unit).font(.system(size: 12)).tone(p.ink3, 0.78) }
        }
        .frame(height: 24)
        Text(sub.isEmpty ? " " : sub).font(.system(size: 12)).tone(p.ink3, 0.78)
      }
      .lineLimit(1).minimumScaleFactor(0.7)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 11).padding(.vertical, 9)
      .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
        .fill(mode == .fullColor ? p.track.opacity(0.35) : Color.white.opacity(0.1)))
      .accessibilityElement(children: .combine)
    }
  }

  // MARK: - Lock screen

  /// A closed ring with the icon over the number.
  struct LockRing: View {
    let symbol: String
    let value: String
    let frac: Double

    var body: some View {
      ZStack {
        AccessoryWidgetBackground()
        if frac >= 0 {
          Circle().stroke(.white.opacity(0.25), lineWidth: 5).padding(2.5)
          Circle().trim(from: 0, to: min(frac, 1))
            .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            .rotationEffect(.degrees(-90)).padding(2.5)
            .widgetAccentable()
        }
        VStack(spacing: 0) {
          Image(systemName: symbol).font(.system(size: value.isEmpty ? 20 : 11, weight: .semibold))
          if !value.isEmpty {
            let lines = SW.ringLines(value)
            Text(lines.joined(separator: "\n"))
              .font(.system(size: lines.count > 1 ? 12 : 17, weight: .semibold).monospacedDigit())
              .multilineTextAlignment(.center)
              .lineLimit(lines.count).minimumScaleFactor(0.5)
          }
        }
        .padding(.horizontal, 9)
      }
    }
  }

  /// The number, its name, and a bar where there is something to fill it with.
  struct LockBar: View {
    let symbol: String
    let value: String
    let name: String
    let frac: Double
    var aim: Double = -1

    var body: some View {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 5) {
          Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
          Text(value).font(.system(size: 16, weight: .semibold).monospacedDigit())
        }
        .widgetAccentable()
        Text(name).font(.system(size: 13)).foregroundStyle(.secondary)
        if frac >= 0 {
          GeometryReader { g in
            ZStack(alignment: .leading) {
              Capsule().fill(.white.opacity(0.25))
              Capsule().fill(.white)
                .frame(width: max(6, g.size.width * min(frac, 1))).widgetAccentable()
              if aim >= 0 {
                Rectangle().fill(.white).frame(width: 2, height: 10)
                  .offset(x: g.size.width * min(aim, 1) - 1)
              }
            }
          }
          .frame(height: 6).padding(.top, 2)
        }
      }
      .lineLimit(1).minimumScaleFactor(0.7)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

extension View {
  /// [color], or white at [fade] where the system draws the widget in one tint.
  func tone(_ color: Color, _ fade: Double = 1) -> some View {
    modifier(SW.Tone(color: color, fade: fade))
  }
}
