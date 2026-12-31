//
//  OpenStrapWidget.swift
//  OpenStrapWidget
//
//  The home/lock-screen face of the app's daily snapshot. Nothing else: this is
//  a local-first app with no backend and no account, so there is nothing for a
//  widget to fetch. `WidgetService.refresh()` publishes after every derive and
//  on every foreground; that is the only refresh there is.
//
//  IT IS THE SAME THREE RINGS AS HOME NOW — Recovery · Strain · Sleep, in that
//  order, with the number inside the ring and its name under it. It used to be
//  a readiness headline over Strain · Sleep · HRV, which was the previous
//  design system's home screen; HRV stopped being one of Home's rings in the
//  rebuild and lives on its own widget (OpenStrapOvernightWidget) instead.
//
//  HONESTY: nothing here may look current when it isn't, and nothing here may
//  look measured when it isn't.
//
//   · Freshness is computed at RENDER time from `updated_at`, not from the
//     `has_data` bool frozen at push time — see `SW.fresh`.
//   · The four ring states (measured / calibrating / unscaled / absent) arrive
//     resolved from Dart. Before that this file drew one dimmed empty circle
//     for every absence, so "four more nights and this fills in" and "the band
//     recorded nothing all night" were the same picture, forever.
//   · An absence is a WORD and a reason, never a dash and never an arc at zero
//     — an arc at zero reads as a score of zero, which is a lie about the user.
//

import WidgetKit
import SwiftUI

// MARK: - Model

struct OpenStrapEntry: TimelineEntry {
  var date: Date
  let snap: SW.Snapshot
  /// Settings › Vitals only: the Vitals widget's readings, and this widget
  /// draws that face instead (the app publishes no recovery or strain then).
  /// nil when the setting is off.
  var vitals: SW.Vitals? = nil

  var fresh: Bool { SW.fresh(snap, at: date) }

  static let placeholder = OpenStrapEntry(date: Date(), snap: .placeholder)

  static func now(_ snap: SW.Snapshot, at date: Date) -> OpenStrapEntry {
    OpenStrapEntry(date: date, snap: SW.dated(snap, at: date),
                   vitals: SW.vitalsOnly ? SW.dated(SW.readVitals(), snap, at: date) : nil)
  }
}

// MARK: - Provider

struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> OpenStrapEntry { .placeholder }

  func getSnapshot(in context: Context, completion: @escaping (OpenStrapEntry) -> Void) {
    completion(context.isPreview
               ? .placeholder
               : .now(SW.read(), at: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<OpenStrapEntry>) -> Void) {
    let snap = SW.read()
    let vitals = SW.vitalsOnly ? SW.readVitals() : nil
    completion(SW.timeline(snap, Date()) {
      let at = $0
      return OpenStrapEntry(date: at, snap: SW.dated(snap, at: at),
                            vitals: vitals.map { SW.dated($0, snap, at: at) })
    })
  }
}

// MARK: - The trio

/// Which ring. The three the app can stand behind on a home screen: what the
/// night gave back, what the day has cost, and what the night was made of —
/// the same three, in the same order, as `HomeRingKind` on Home.
enum Trio: CaseIterable {
  case recovery, strain, sleep

  var label: String {
    switch self {
    case .recovery: return SW.word("recovery", String(localized: "Recovery"))
    case .strain: return SW.word("strain", String(localized: "Strain"))
    case .sleep: return SW.word("sleep", String(localized: "Sleep"))
    }
  }

  /// Home's glyphs, but not its battery for Recovery: these widgets show the
  /// band's real battery beside it.
  var symbol: String {
    switch self {
    case .recovery: return "bolt.heart.fill"
    case .strain: return "bolt.fill"
    case .sleep: return "moon.fill"
    }
  }

  func data(_ s: SW.Snapshot) -> SW.RingData {
    switch self {
    case .recovery: return s.recovery
    case .strain: return s.strain
    case .sleep: return s.sleep
    }
  }

  /// Recovery wears its band's colour, the other two their domain accent.
  func accent(_ s: SW.Snapshot, _ p: SW.Pal) -> Color {
    switch self {
    case .recovery: return SW.tierColor(s.tier, p)
    case .strain: return p.move
    case .sleep: return p.sleep
    }
  }
}

extension Trio {
  /// The line under the ring's name: Recovery's word, the strain to aim for,
  /// the sleep needed.
  func fact(_ s: SW.Snapshot) -> String {
    SW.fact(data(s), measured: self == .strain ? s.more.aimLabel : nil)
  }

  func aim(_ s: SW.Snapshot) -> Double {
    self == .strain && data(s).measured ? s.more.aim : -1
  }

  /// The first ring that is missing and said why. One line is what a widget
  /// can afford; the rest is one tap away in the app.
  static func gap(_ s: SW.Snapshot) -> Trio? {
    allCases.first { !$0.data(s).why.isEmpty }
  }
}

/// The three across.
private struct TrioRow: View {
  let snap: SW.Snapshot
  let size: CGFloat
  let line: CGFloat

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      ForEach(Trio.allCases, id: \.self) { k in
        SW.RingColumn(name: k.label, fact: k.fact(snap), r: k.data(snap), symbol: k.symbol,
                      accent: k.accent(snap, SW.pal), size: size, line: line, aim: k.aim(snap))
      }
    }
  }
}

/// The three rings, with the day's word and the battery in the fourth corner.
private struct SmallView: View {
  let snap: SW.Snapshot
  let date: Date

  private func ring(_ k: Trio) -> some View {
    SW.NumberRing(r: k.data(snap), symbol: k.symbol, accent: k.accent(snap, SW.pal),
                  size: 64, line: 6, aim: k.aim(snap))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(k.label)
      .accessibilityValue(k.data(snap).value)
  }

  var body: some View {
    Grid(horizontalSpacing: 10, verticalSpacing: 10) {
      GridRow {
        // Centred where a fourth ring would be: over Strain, level with
        // Recovery.
        VStack(spacing: 3) {
          Text(Trio.recovery.fact(snap)).font(.system(size: 15, weight: .semibold))
            .tone(SW.pal.ink).lineLimit(2).minimumScaleFactor(0.5)
            .multilineTextAlignment(.center)
          SW.BatteryMark(more: snap.more, date: date)
        }
        .frame(width: 64, height: 64)
        ring(.recovery)
      }
      GridRow { ring(.strain); ring(.sleep) }
    }
  }
}

/// The last line: why a ring is empty, else the last sync and the battery.
private struct LastLine: View {
  let snap: SW.Snapshot
  let date: Date
  var body: some View {
    if let g = Trio.gap(snap) {
      HStack(alignment: .bottom, spacing: 8) {
        SW.GapRow(label: g.label, symbol: g.symbol, why: g.data(snap).why)
          .frame(maxWidth: .infinity, alignment: .leading)
        SW.BatteryMark(more: snap.more, date: date)
      }
    } else {
      SW.FootLine(more: snap.more, date: date)
    }
  }
}

/// The default: three across, each as Home draws it.
private struct RingColumn: View {
  let kind: Trio
  let snap: SW.Snapshot
  var size: CGFloat = 88

  var body: some View {
    SW.NumberDial(label: kind.label, r: kind.data(snap), symbol: kind.symbol,
                  accent: kind.accent(snap, SW.pal), size: size, line: 8)
      .frame(maxWidth: .infinity)
  }
}

private struct MediumView: View {
  let snap: SW.Snapshot

  /// The first ring that is missing and said why. One line is what a medium
  /// widget can afford; the rest is one tap away in the app.
  private var gap: Trio? {
    Trio.allCases.first { !$0.data(snap).why.isEmpty }
  }

  /// The rings give way to the words under them.
  private var size: CGFloat {
    if gap != nil { return 58 }
    return Trio.allCases.allSatisfy { $0.data(snap).measured } ? 92 : 80
  }

  var body: some View {
    VStack(spacing: 8) {
      HStack(alignment: .top, spacing: 4) {
        ForEach(Array(Trio.allCases.enumerated()), id: \.offset) { _, k in
          RingColumn(kind: k, snap: snap, size: size)
        }
      }
      if let g = gap {
        SW.GapRow(label: g.label, symbol: g.symbol, why: g.data(snap).why)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }
}

/// The rings, small, beside the day's other numbers. The two sides share one
/// grid of four lines: the rings stand on the first two, and the word sits
/// just over the last sync, which shares a baseline with the battery.
private struct DetailView: View {
  let snap: SW.Snapshot
  let date: Date

  private func figure(_ symbol: String, _ color: Color, _ name: String, _ value: String,
                      _ unit: String = "") -> some View {
    let p = SW.pal
    return HStack(spacing: 6) {
      Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
        .tone(color).widgetAccentable().frame(width: 20)
      if value.isEmpty {
        Text(SW.notMeasured).font(.system(size: 12)).tone(p.ink3, 0.78).lineLimit(2)
      } else {
        Text(value).font(SW.num(15)).tone(p.ink)
        if !unit.isEmpty { Text(unit).font(.system(size: 11)).tone(p.ink3, 0.78) }
      }
      Spacer(minLength: 0)
    }
    .lineLimit(1).minimumScaleFactor(0.7)
    .frame(maxHeight: .infinity)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(name)
  }

  var body: some View {
    let p = SW.pal
    let m = snap.more
    let batt = m.battery(at: date)
    let low = (batt ?? 100) < SW.batteryLow && !m.battCharging
    HStack(spacing: 14) {
      VStack(spacing: 0) {
        HStack(spacing: 8) {
          ForEach(Trio.allCases, id: \.self) { k in
            SW.NumberRing(r: k.data(snap), symbol: k.symbol, accent: k.accent(snap, p),
                          size: 64, line: 6, aim: k.aim(snap))
              .accessibilityElement(children: .ignore)
              .accessibilityLabel(k.label)
              .accessibilityValue(k.data(snap).value)
          }
        }
        .frame(maxHeight: .infinity)
        VStack(alignment: .leading, spacing: 0) {
          if let g = Trio.gap(snap) {
            SW.GapRow(label: g.label, symbol: g.symbol, why: g.data(snap).why)
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
          } else {
            Text(Trio.recovery.fact(snap)).font(.system(size: 17, weight: .semibold)).tone(p.ink)
              // Just over the last sync, as one block with it.
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
              .offset(y: 4)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
              Text(m.synced(at: date)).font(.system(size: 12)).tone(p.ink3, 0.78)
              // Stands in for the battery's percent, so both share a baseline.
              Text(verbatim: "0").font(SW.num(15)).hidden()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
          }
        }
        .lineLimit(Trio.gap(snap) == nil ? 1 : 2).minimumScaleFactor(0.7)
        .frame(maxHeight: .infinity)
      }
      .frame(width: 208)
      Rectangle().tone(p.track.opacity(0.7), 0.25).frame(width: 1)
      VStack(spacing: 0) {
        figure("waveform.path.ecg", p.good, SW.hrvName, snap.hrv >= 0 ? "\(snap.hrv)" : "", "ms")
        figure("heart.fill", p.bad, SW.word("rhr", String(localized: "Resting HR")),
               snap.rhr >= 0 ? "\(snap.rhr)" : "", "bpm")
        figure("figure.walk", p.warn, SW.word("steps", String(localized: "Steps")), m.steps)
        // A level that is unknown or too old leaves its line empty.
        if let batt {
          figure(SW.batterySymbol(batt, charging: m.battCharging), low ? p.bad : p.ink3,
                 String(localized: "Band Battery"), "\(batt)%")
        } else {
          Color.clear.frame(maxHeight: .infinity)
        }
      }
    }
  }
}

/// Recovery leads; strain and sleep are bars. The word under the ring shares
/// its line with the last sync and the battery.
struct LeadView: View {
  let snap: SW.Snapshot
  let date: Date

  var body: some View {
    let p = SW.pal
    let gap = Trio.gap(snap)
    VStack(spacing: 6) {
      HStack(spacing: 18) {
        SW.NumberRing(r: snap.recovery, symbol: Trio.recovery.symbol,
                      accent: Trio.recovery.accent(snap, p),
                      // Smaller where a reason takes two lines below.
                      size: gap == nil ? 108 : 96, line: 10)
          .frame(width: 108)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(Trio.recovery.label)
          .accessibilityValue(snap.recovery.value)
        VStack(spacing: 14) {
          SW.BarRow(name: Trio.strain.label, r: snap.strain, fact: Trio.strain.fact(snap),
                    color: p.move, aim: Trio.strain.aim(snap))
          SW.BarRow(name: Trio.sleep.label, r: snap.sleep, fact: Trio.sleep.fact(snap),
                    color: p.sleep)
        }
      }
      HStack(alignment: .firstTextBaseline, spacing: 18) {
        Text(Trio.recovery.fact(snap)).font(.system(size: 15, weight: .semibold)).tone(p.ink)
          .lineLimit(1).minimumScaleFactor(0.6).frame(width: 108)
        if let gap {
          Text(gap.data(snap).why).font(.system(size: 11)).tone(p.ink3, 0.78)
            .lineLimit(2).minimumScaleFactor(0.8)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
          SW.FootLine(more: snap.more, date: date)
        }
      }
    }
  }
}

private struct LargeView: View {
  let snap: SW.Snapshot
  let date: Date

  var body: some View {
    VStack(spacing: 12) {
      TrioRow(snap: snap, size: Trio.gap(snap) == nil ? 86 : 78, line: 8)
      Spacer(minLength: 0)
      MoreTiles(snap: snap, date: date, vitals: true)
      Spacer(minLength: 0)
      LastLine(snap: snap, date: date)
    }
  }
}

/// The large widget's tiles. HRV and resting heart rate are left out where the
/// rings above already are those two (Vitals only).
struct MoreTiles: View {
  let snap: SW.Snapshot
  let date: Date
  let vitals: Bool

  private func reading(_ n: Int, _ symbol: String, _ color: Color, _ name: String,
                       _ unit: String, _ sub: String) -> SW.Tile {
    n >= 0
      ? SW.Tile(symbol: symbol, color: color, name: name, value: "\(n)", unit: unit, sub: sub)
      : SW.Tile(symbol: symbol, color: color, name: name,
                value: SW.notMeasured, quiet: true)
  }

  private var steps: SW.Tile {
    let m = snap.more
    return SW.Tile(symbol: "figure.walk", color: SW.pal.warn,
                   name: SW.word("steps", String(localized: "Steps")),
                   value: m.steps.isEmpty ? SW.notMeasured : m.steps,
                   sub: m.stepsSub, quiet: m.steps.isEmpty)
  }

  /// The next alarm. One that has passed is not the next one.
  private var alarm: SW.Tile {
    let m = snap.more
    let name = SW.word("alarm", String(localized: "Alarm"))
    let at = Date(timeIntervalSince1970: Double(m.alarmAt))
    guard m.alarmAt > 0, at > date else {
      return SW.Tile(symbol: "alarm", color: SW.pal.sleep, name: name,
                     value: SW.word("alarm_none", String(localized: "Not set")), quiet: true)
    }
    let cal = Calendar.current
    let tomorrow = cal.date(byAdding: .day, value: 1, to: date) ?? date
    let day = cal.isDate(at, inSameDayAs: date) ? SW.word("today", String(localized: "Today"))
      : cal.isDate(at, inSameDayAs: tomorrow) ? SW.word("tomorrow", String(localized: "Tomorrow"))
      : m.alarmDate
    return SW.Tile(symbol: "alarm", color: m.alarmConfirmed ? SW.pal.sleep : SW.pal.warn,
                   name: name, value: m.alarmTime,
                   sub: m.alarmConfirmed ? day : SW.word("alarm_unsure", String(localized: "Not confirmed")))
  }

  var body: some View {
    let p = SW.pal
    let v = SW.readVitals()
    VStack(spacing: 10) {
      if vitals {
        HStack(spacing: 10) {
          reading(snap.hrv, "waveform.path.ecg", p.good, SW.hrvName, "ms", v.hrv.sub)
          reading(snap.rhr, "heart.fill", p.bad,
                  SW.word("rhr", String(localized: "Resting HR")), "bpm", v.rhr.sub)
        }
      }
      HStack(spacing: 10) { steps; alarm }
    }
  }
}

// MARK: - Accessory families

private struct AccessoryCircularView: View {
  let snap: SW.Snapshot
  var body: some View { LockCircle(kind: .recovery, snap: snap) }
}

/// One ring on the lock screen. No arc and no number without a reading: a ring
/// at zero is indistinguishable from a score OF zero.
struct LockCircle: View {
  let kind: Trio
  let snap: SW.Snapshot
  var body: some View {
    let r = kind.data(snap)
    SW.LockRing(symbol: kind.symbol, value: r.measured ? r.value : "",
                frac: r.measured ? r.frac : -1)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(kind.label) \(r.value)")
  }
}

/// One ring as a bar, or the word for its absence and the reason.
struct LockRow: View {
  let kind: Trio
  let snap: SW.Snapshot
  var body: some View {
    let r = kind.data(snap)
    if r.measured {
      let fact = kind.fact(snap)
      SW.LockBar(symbol: kind.symbol, value: r.value,
                 name: fact.isEmpty ? kind.label : "\(kind.label) · \(fact)",
                 frac: r.frac, aim: kind.aim(snap))
    } else {
      VStack(alignment: .leading, spacing: 2) {
        Text(kind.label).font(.system(size: 13, weight: .bold)).widgetAccentable()
        Text(kind.fact(snap)).font(.system(size: 13, weight: .semibold))
        Text(r.why).font(.system(size: 12)).foregroundStyle(.secondary)
      }
      .lineLimit(1).minimumScaleFactor(0.7)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

private struct AccessoryRectangularView: View {
  let snap: SW.Snapshot
  let date: Date
  var body: some View {
    let r = snap.recovery
    VStack(alignment: .leading, spacing: 2) {
      // The word comes with the number, so a provisional one never reads as
      // final ("58 · Finishing up").
      Text([r.value.first?.isNumber ?? false ? r.value : Trio.recovery.label,
            Trio.recovery.fact(snap)].joined(separator: " · "))
        .font(.system(size: 15, weight: .bold)).widgetAccentable()
      // Only the rings that are actually reporting. An absent metric is left
      // out of the line rather than printed as a dash.
      Text([Trio.strain, .sleep].filter { $0.data(snap).measured }
        .map { "\($0.label) \($0.data(snap).value)" }.joined(separator: "  "))
        .font(.system(size: 13, weight: .medium))
      if let pct = snap.more.battery(at: date) {
        Label("\(pct)%", systemImage: snap.more.battCharging ? "bolt.fill" : "battery.75percent")
          .font(.system(size: 12)).foregroundStyle(.secondary)
      } else {
        Text(Trio.gap(snap)?.data(snap).why ?? "")
          .font(.system(size: 12)).foregroundStyle(.secondary)
      }
    }
    .lineLimit(1).minimumScaleFactor(0.7)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

// MARK: - Widget

struct OpenStrapWidgetEntryView: View {
  @Environment(\.widgetFamily) var family
  var entry: OpenStrapEntry

  var body: some View {
    if let v = entry.vitals {
      // Settings › Vitals only: the Vitals widget's face, as Today's tile.
      OpenStrapVitalsWidgetEntryView(
        entry: VitalsEntry(date: entry.date, snap: entry.snap, vitals: v))
    } else {
      content.strapBackground(family)
    }
  }

  @ViewBuilder private var content: some View {
    if !entry.fresh {
      SW.NoData()
    } else {
      switch family {
      case .systemSmall: SmallView(snap: entry.snap, date: entry.date)
      case .systemMedium: MediumView(snap: entry.snap)
      case .systemLarge: LargeView(snap: entry.snap, date: entry.date)
      case .accessoryCircular: AccessoryCircularView(snap: entry.snap)
      case .accessoryRectangular: AccessoryRectangularView(snap: entry.snap, date: entry.date)
      case .accessoryInline:
        Text(entry.snap.recovery.measured
             ? String(localized: "Recovery \(entry.snap.recovery.value)")
             : "OpenStrap · \(entry.snap.recovery.value.lowercased())"
               + (entry.snap.recovery.calibrating && !entry.snap.recovery.sub.isEmpty
                  ? " · \(entry.snap.recovery.sub.lowercased())" : ""))
      default: SmallView(snap: entry.snap, date: entry.date)
      }
    }
  }
}

struct OpenStrapWidget: Widget {
  let kind: String = "OpenStrapWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: Provider()) { entry in
      OpenStrapWidgetEntryView(entry: entry)
    }
    .configurationDisplayName("OpenStrap")
    .description("Recovery, strain and sleep at a glance.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                        .accessoryCircular, .accessoryRectangular, .accessoryInline])
  }
}

/// The same rings with HRV, resting heart rate, steps and the band's battery
/// beside them.
struct OpenStrapDetailWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OpenStrapDetailWidget", provider: Provider()) {
      DetailEntryView(entry: $0)
    }
    .configurationDisplayName(String(localized: "Today in detail"))
    .description(String(localized: "Your rings, HRV, resting heart rate, steps and band battery."))
    .supportedFamilies([.systemMedium])
  }
}

struct DetailEntryView: View {
  @Environment(\.widgetFamily) private var family
  let entry: OpenStrapEntry

  var body: some View {
    if let v = entry.vitals {
      OpenStrapVitalsWidgetEntryView(
        entry: VitalsEntry(date: entry.date, snap: entry.snap, vitals: v))
    } else {
      Group {
        if !entry.fresh {
          SW.NoData()
        } else if entry.snap.hrv < 0, entry.snap.rhr < 0, entry.snap.more.steps.isEmpty {
          // With no number to put beside them, the rings have the card.
          MediumView(snap: entry.snap)
        } else {
          DetailView(snap: entry.snap, date: entry.date)
        }
      }
      .strapBackground(family)
    }
  }
}
