//
//  OpenStrapSingleWidgets.swift
//  OpenStrapWidget
//
//  Recovery and Strain on their own: one ring over the two figures behind it,
//  as the Sleep widget has it. Recovery's medium size puts Strain and Sleep
//  beside it as bars. Both are scores, so Settings › Vitals only turns
//  them into what is measured: Recovery into the Overnight widget's face, and
//  Strain into the day's steps.
//

import WidgetKit
import SwiftUI

private struct RecoveryFace: View {
  let snap: SW.Snapshot
  var body: some View {
    var figures: [SW.Figure] = []
    if snap.hrv >= 0 { figures.append(SW.Figure(label: "HRV", value: "\(snap.hrv)", unit: "ms")) }
    if snap.rhr >= 0 {
      figures.append(SW.Figure(label: SW.word("rhr", String(localized: "Resting HR")),
                               value: "\(snap.rhr)", unit: "bpm"))
    }
    return SW.SingleFace(name: Trio.recovery.label, r: snap.recovery, symbol: Trio.recovery.symbol,
                         accent: Trio.recovery.accent(snap, SW.pal), figures: figures,
                         note: snap.recovery.sub)
  }
}

private struct StrainFace: View {
  let snap: SW.Snapshot
  var body: some View {
    let m = snap.more
    var figures: [SW.Figure] = []
    if !m.aimValue.isEmpty {
      figures.append(SW.Figure(label: SW.word("target", String(localized: "Target")), value: m.aimValue))
    }
    if !m.steps.isEmpty {
      figures.append(SW.Figure(label: SW.word("steps", String(localized: "Steps")), value: m.steps))
    }
    return SW.SingleFace(name: Trio.strain.label, r: snap.strain, symbol: Trio.strain.symbol,
                         accent: SW.pal.move, aim: Trio.strain.aim(snap), figures: figures,
                         note: snap.strain.sub)
  }
}

/// The day's steps against the goal.
private struct StepsFace: View {
  @Environment(\.widgetFamily) private var family
  let snap: SW.Snapshot

  var body: some View {
    let m = snap.more
    let name = SW.word("steps", String(localized: "Steps"))
    let has = !m.steps.isEmpty
    let value = has ? m.steps : String(localized: "Not measured")
    let r = SW.RingData(state: has ? 0 : 2, value: value, sub: m.stepsSub, why: "", frac: m.stepsFrac)
    switch family {
    case .accessoryCircular:
      SW.LockRing(symbol: "figure.walk", value: m.steps, frac: m.stepsFrac)
    case .accessoryRectangular:
      SW.LockBar(symbol: "figure.walk", value: value, name: name, frac: m.stepsFrac)
    case .accessoryInline:
      Text("\(name) \(value)")
    default:
      SW.SingleFace(name: name, r: r, symbol: "figure.walk", accent: SW.pal.warn,
                    figures: [], note: m.stepsSub)
    }
  }
}

struct RecoveryEntryView: View {
  @Environment(\.widgetFamily) private var family
  let entry: OpenStrapEntry

  var body: some View {
    if let v = entry.vitals, family == .systemMedium {
      OpenStrapVitalsWidgetEntryView(
        entry: VitalsEntry(date: entry.date, snap: entry.snap, vitals: v))
    } else if entry.vitals != nil {
      OpenStrapOvernightWidgetEntryView(entry: OvernightEntry(date: entry.date, snap: entry.snap))
    } else {
      Group {
        if !entry.fresh {
          SW.NoData()
        } else if family == .accessoryCircular {
          LockCircle(kind: .recovery, snap: entry.snap)
        } else if family == .accessoryRectangular {
          LockRow(kind: .recovery, snap: entry.snap)
        } else if family == .systemMedium {
          LeadView(snap: entry.snap, date: entry.date)
        } else {
          RecoveryFace(snap: entry.snap)
        }
      }
      .strapBackground(family)
    }
  }
}

struct StrainEntryView: View {
  @Environment(\.widgetFamily) private var family
  let entry: OpenStrapEntry

  var body: some View {
    Group {
      if !entry.fresh {
        SW.NoData()
      } else if entry.vitals != nil {
        StepsFace(snap: entry.snap)
      } else if family == .accessoryCircular {
        LockCircle(kind: .strain, snap: entry.snap)
      } else if family == .accessoryRectangular {
        LockRow(kind: .strain, snap: entry.snap)
      } else {
        StrainFace(snap: entry.snap)
      }
    }
    .strapBackground(family)
  }
}

struct OpenStrapRecoveryWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OpenStrapRecoveryWidget", provider: Provider()) {
      RecoveryEntryView(entry: $0)
    }
    .configurationDisplayName(String(localized: "Recovery"))
    .description(String(localized: "Your recovery, with HRV and resting heart rate."))
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
  }
}

struct OpenStrapStrainWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OpenStrapStrainWidget", provider: Provider()) {
      StrainEntryView(entry: $0)
    }
    .configurationDisplayName(String(localized: "Strain"))
    .description(String(localized: "Today's strain against your target, and your steps."))
    .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
  }
}
