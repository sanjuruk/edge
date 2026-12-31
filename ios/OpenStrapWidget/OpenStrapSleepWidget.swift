//
//  OpenStrapSleepWidget.swift
//  OpenStrapWidget
//
//  Last night, on its own. The one number people look for before they open
//  anything, and the moment they want it — first unlock of the morning — is the
//  moment a lock-screen widget is on screen anyway.
//
//  It is the trio's sleep ring at full size over the two figures that do not
//  fit in a third of a card: the sleep needed and efficiency. Everything it renders is resolved by
//  `WidgetService.push`, including whether there is a need to measure the night
//  against at all — a night with no LEARNED need draws an open track and says
//  "No target yet" rather than filling against a hardcoded 8 h that is not this
//  user's.
//

import WidgetKit
import SwiftUI

struct SleepEntry: TimelineEntry {
  var date: Date
  let snap: SW.Snapshot

  var fresh: Bool { SW.fresh(snap, at: date) }
  static let placeholder = SleepEntry(date: Date(), snap: .placeholder)
}

struct SleepProvider: TimelineProvider {
  func placeholder(in context: Context) -> SleepEntry { .placeholder }

  func getSnapshot(in context: Context, completion: @escaping (SleepEntry) -> Void) {
    let now = Date()
    completion(context.isPreview
               ? .placeholder : SleepEntry(date: now, snap: SW.dated(SW.read(), at: now)))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<SleepEntry>) -> Void) {
    let snap = SW.read()
    completion(SW.timeline(snap, Date()) { SleepEntry(date: $0, snap: SW.dated(snap, at: $0)) })
  }
}

private struct SleepSmallView: View {
  let snap: SW.Snapshot

  /// What the night is measured against, and how much of it was sleep. In
  /// Vitals only that is your average, said as one line, never a need.
  private var figures: [SW.Figure] {
    var out: [SW.Figure] = []
    if !SW.vitalsOnly, let need = SW.needText {
      out.append(SW.Figure(label: SW.word("need", String(localized: "Need")), value: need))
    }
    if snap.efficiency >= 0 {
      out.append(SW.Figure(label: SW.word("efficiency", String(localized: "Efficiency")),
                           value: "\(snap.efficiency)%"))
    }
    return out.count == 2 ? out : []
  }

  var body: some View {
    SW.SingleFace(name: SW.word("sleep", String(localized: "Sleep")), r: snap.sleep,
                  symbol: "moon.fill", accent: SW.pal.sleep, figures: figures,
                  note: snap.sleep.sub)
  }
}

struct OpenStrapSleepWidgetEntryView: View {
  @Environment(\.widgetFamily) var family
  var entry: SleepEntry

  var body: some View {
    content.strapBackground(family)
  }

  @ViewBuilder private var content: some View {
    if !entry.fresh {
      SW.NoData()
    } else {
      switch family {
      case .accessoryCircular:
        LockCircle(kind: .sleep, snap: entry.snap)
      case .accessoryRectangular: LockRow(kind: .sleep, snap: entry.snap)
      case .accessoryInline:
        Text(entry.snap.sleep.measured
             ? String(localized: "Slept \(entry.snap.sleep.value)")
             : "OpenStrap · \(entry.snap.sleep.value.lowercased())")
      default: SleepSmallView(snap: entry.snap)
      }
    }
  }
}

struct OpenStrapSleepWidget: Widget {
  let kind: String = "OpenStrapSleepWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: SleepProvider()) { entry in
      OpenStrapSleepWidgetEntryView(entry: entry)
    }
    .configurationDisplayName("Last night")
    .description("How long you slept, against the need the app has learned.")
    .supportedFamilies([.systemSmall, .accessoryCircular,
                        .accessoryRectangular, .accessoryInline])
  }
}
