//
//  OpenStrapBatteryWidget.swift
//  OpenStrapWidget
//
//  Lock-screen (and home-screen) widget showing the BAND's battery level.
//
//  Battery is a live BLE value (GET_BATTERY / HELLO) that only the app knows —
//  it is NOT part of /today — so unlike OpenStrapWidget this one does NOT
//  self-refresh over the network. It renders the last snapshot the app wrote
//  into the shared App Group (keys batt_pct / batt_charging / batt_at) the last
//  time the band was connected. Until we have ever seen the band it says so in
//  words — it never draws a bar at empty, which reads as "0%".
//
//  Primary surface is the lock screen (accessory* families); a systemSmall
//  variant is included so it can also live on the home screen.
//

import WidgetKit
import SwiftUI

private let kAppGroup = AppGroup.identifier

// MARK: - Model

/// A battery reading older than this is not the band's current level — we
/// simply have not talked to it. Shorter than the metrics widget's 26 h
/// (OpenStrapWidget.swift) on purpose: readiness describes a night that stays
/// true all day, a battery percentage describes right now.
private let kBattStaleAfter = SW.batteryStaleAfter

struct BatteryEntry: TimelineEntry {
  var date: Date
  let name: String      // the band's advertising name (falls back to "Band")
  let pct: Int          // -1 = never seen the band
  let charging: Bool
  let updatedAt: Int    // epoch seconds, 0 = unknown
  /// "about 2 days left"; "" when the app would not say.
  var left = ""

  static let placeholder = BatteryEntry(
    date: Date(), name: "Band", pct: 68, charging: false,
    updatedAt: Int(Date().timeIntervalSince1970))

  var hasData: Bool { pct >= 0 }

  /// Computed from THIS ENTRY'S date, not from `Date()` at read time — the same
  /// reason the metrics widget does it: a flag frozen when the timeline was
  /// built can never go stale on its own, so WidgetKit renders the flip from an
  /// entry it already holds (see getTimeline).
  var stale: Bool {
    guard hasData, updatedAt > 0 else { return false }
    return date.timeIntervalSince1970 - Double(updatedAt) >= kBattStaleAfter
  }

  /// The instant this reading stops being the band's current level.
  var stalenessDeadline: Date? {
    guard hasData, updatedAt > 0 else { return nil }
    let at = Date(timeIntervalSince1970: Double(updatedAt) + kBattStaleAfter)
    return at > date ? at : nil
  }

  func at(_ d: Date) -> BatteryEntry { var c = self; c.date = d; return c }
  var t: Double { pct >= 0 ? min(max(Double(pct) / 100.0, 0), 1) : 0 }

  /// `charging` is a fact about the moment the app last wrote, so it goes stale
  /// with the level it came with. Without this the widget said "Charging" in
  /// blue, with a bolt, about a band that came off the puck four days ago —
  /// the charge branch was tested before the staleness branch everywhere.
  /// Mirrored in OpenStrapBatteryWidgetProvider.kt — keep the two in step.
  var chargingNow: Bool { charging && !stale }

  /// Red when low, as Today draws it, else the one green.
  var low: Bool { !chargingNow && pct >= 0 && pct < SW.batteryLow }
  func color(_ p: SW.Pal) -> Color {
    !hasData || stale ? p.ink3 : (low ? p.bad : p.good)
  }

  var valueText: String { pct >= 0 ? "\(pct)%" : "" }

  /// Icon: a charging bolt while plugged in, otherwise the band glyph
  /// (mirrors the app's device icon, HugeIcons SmartWatch01).
  var symbol: String { chargingNow ? "bolt.fill" : "applewatch" }
}

// MARK: - Shared store (App Group, read-only here)

private enum BatteryStore {
  static func read() -> BatteryEntry {
    let d = UserDefaults(suiteName: kAppGroup)
    let pct = d?.object(forKey: "batt_pct") as? Int ?? -1
    let charging = d?.object(forKey: "batt_charging") as? Bool ?? false
    let at = d?.object(forKey: "batt_at") as? Int ?? 0
    let raw = (d?.string(forKey: "batt_name") ?? "").trimmingCharacters(in: .whitespaces)
    let name = raw.isEmpty ? String(localized: "Band") : raw
    return BatteryEntry(date: Date(), name: name, pct: pct, charging: charging,
                        updatedAt: at, left: d?.string(forKey: "batt_left") ?? "")
  }
}

// MARK: - Provider
// No network refresh — the app pushes new readings + calls reloadAllTimelines.
// We still re-render every ~30 min so the staleness flag can flip on its own.

struct BatteryProvider: TimelineProvider {
  func placeholder(in context: Context) -> BatteryEntry { .placeholder }

  func getSnapshot(in context: Context, completion: @escaping (BatteryEntry) -> Void) {
    completion(context.isPreview ? .placeholder : BatteryStore.read())
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<BatteryEntry>) -> Void) {
    // Second entry at the staleness deadline: the reading labels itself "last
    // known" at exactly that moment with no process wake. The 30-min `.after`
    // only picks up a newer snapshot.
    let now = Date()
    let entry = BatteryStore.read().at(now)
    var entries = [entry]
    if let deadline = entry.stalenessDeadline { entries.append(entry.at(deadline)) }
    let next = Calendar.current.date(byAdding: .minute, value: 30, to: now)
      ?? now.addingTimeInterval(1800)
    completion(Timeline(entries: entries, policy: .after(next)))
  }
}

// MARK: - Views

/// The level as a ring, and one line that says what to make of it.
private struct BatterySmallView: View {
  let e: BatteryEntry

  /// A reading we can no longer vouch for names itself; dimming alone does not
  /// say anything.
  private var line: String {
    if !e.hasData { return String(localized: "Not connected yet") }
    if e.stale { return String(localized: "Last known level") }
    if e.chargingNow { return SW.word("batt_charging", String(localized: "Charging")) }
    if e.low { return SW.word("batt_low", String(localized: "Low battery")) }
    return e.left.isEmpty ? e.name : e.left.prefix(1).uppercased() + e.left.dropFirst()
  }

  var body: some View {
    let p = SW.pal
    VStack(spacing: 10) {
      ZStack {
        // No arc without a reading: a ring at empty reads as "0%".
        SW.Ring(frac: e.hasData ? e.t : -1, color: e.color(p), lineWidth: 9)
          .padding(4.5).widgetAccentable()
        VStack(spacing: 2) {
          Image(systemName: e.symbol)
            .font(.system(size: e.hasData ? 13 : 24, weight: .medium)).tone(p.ink3, 0.78)
          if e.hasData {
            Text(e.valueText).font(SW.num(24)).tone(p.ink)
              .lineLimit(1).minimumScaleFactor(0.6)
          }
        }
        .padding(.horizontal, 14)
      }
      .frame(width: 92, height: 92)
      Text(line).font(.system(size: 13, weight: .semibold)).tone(p.ink)
        .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

// An unknown level gets the glyph and a word, never a bar at empty, which
// reads as "0% battery" rather than "we haven't heard from the band".
private struct BatteryRectangularView: View {
  let e: BatteryEntry
  var body: some View {
    if e.hasData {
      SW.LockBar(symbol: e.symbol, value: e.valueText,
                 name: e.stale ? String(localized: "Last known")
                   : (e.left.isEmpty ? e.name : e.left),
                 frac: e.t)
    } else {
      VStack(alignment: .leading, spacing: 3) {
        Label(e.name, systemImage: e.symbol)
          .font(.system(size: 13, weight: .semibold)).widgetAccentable()
        Text("Not connected yet").font(.system(size: 12)).foregroundStyle(.secondary)
      }
      .lineLimit(1)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

struct OpenStrapBatteryEntryView: View {
  @Environment(\.widgetFamily) var family
  var entry: BatteryEntry

  var body: some View {
    // The staleness mute used to be applied only inside BatterySmallView, so a
    // lock-screen complication showed a week-old percentage at full strength.
    // It belongs here, above every family.
    content
      .compositingGroup()
      .opacity(entry.stale ? 0.5 : 1)
      .strapBackground(family)
  }

  @ViewBuilder private var content: some View {
    switch family {
    case .systemSmall:          BatterySmallView(e: entry)
    case .accessoryCircular:
      SW.LockRing(symbol: entry.hasData ? entry.symbol : "applewatch.slash",
                  value: entry.hasData ? "\(entry.pct)" : "", frac: entry.hasData ? entry.t : -1)
    case .accessoryRectangular: BatteryRectangularView(e: entry)
    case .accessoryInline:
      Label(
        entry.hasData
          ? "\(entry.name) \(entry.pct)%\(entry.stale ? " · \(String(localized: "last known"))" : "")"
          : "\(entry.name) not connected",
        systemImage: entry.symbol)
    default: BatterySmallView(e: entry)
    }
  }
}

struct OpenStrapBatteryWidget: Widget {
  let kind: String = "OpenStrapBatteryWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: BatteryProvider()) { entry in
      OpenStrapBatteryEntryView(entry: entry)
    }
    .configurationDisplayName("Band Battery")
    .description("Your band's battery level at a glance.")
    .supportedFamilies([.systemSmall, .accessoryCircular,
                        .accessoryRectangular, .accessoryInline])
  }
}
