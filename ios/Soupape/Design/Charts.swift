import Charts
import SwiftUI

/// Histogramme par mois ou par année ; la période en cours porte l'accent.
struct PeriodChart: View {
    var title: String
    var buckets: (Period) -> [Bucket]
    var format: (Double) -> String
    @State private var period: Period
    @State private var picked: String?

    init(_ title: String, period: Period = .month, format: @escaping (Double) -> String, buckets: @escaping (Period) -> [Bucket]) {
        self.title = title
        self.buckets = buckets
        self.format = format
        _period = State(initialValue: period)
    }

    var body: some View {
        let data = buckets(period)
        let selected = picked.flatMap { k in data.first { key($0.start) == k } } ?? data.last
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                Picker("Période", selection: $period) {
                    ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            if let selected {
                VStack(alignment: .leading, spacing: 1) {
                    Text(format(selected.value)).font(.figure(.title2)).contentTransition(.numericText())
                    Text(label(selected.start)).font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            Chart(data) { b in
                BarMark(x: .value("Période", key(b.start)), y: .value(title, b.value), width: .ratio(0.62))
                    .cornerRadius(5)
                    .foregroundStyle(b.start == selected?.start ? Theme.needle : Theme.ink.opacity(0.82))
                    .accessibilityLabel(label(b.start))
                    .accessibilityValue(format(b.value))
            }
            .chartXSelection(value: $picked)
            .chartXAxis {
                AxisMarks(values: data.map { key($0.start) }) { v in
                    if data.indices.contains(v.index) {
                        let d = data[v.index].start
                        AxisValueLabel {
                            Text(period == .month ? d.formatted(Date.FormatStyle(locale: Fmt.locale).month(.narrow)) : d.formatted(.dateTime.year()))
                        }
                    }
                }
            }
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisGridLine().foregroundStyle(.quaternary); AxisValueLabel() } }
            .frame(height: 150)
        }
        .padding(.vertical, 6)
        .onChange(of: period) { picked = nil }
        .animation(.snappy, value: period)
    }

    private func key(_ d: Date) -> String { Day.formatter.string(from: d) }

    private func label(_ d: Date) -> String {
        period == .month ? Fmt.monthYear(d) : d.formatted(.dateTime.year())
    }
}

/// Courbe d'évolution, un point par relevé.
struct TrendChart: View {
    var points: [SeriesPoint]
    var format: (Double) -> String
    @State private var picked: Date?

    var body: some View {
        let selected = picked.flatMap { d in points.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) } } ?? points.last
        let values = points.map(\.value)
        let low = values.min() ?? 0, high = values.max() ?? 1
        let margin = max((high - low) * 0.25, high * 0.02)
        VStack(alignment: .leading, spacing: 14) {
            if let selected {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(format(selected.value)).font(.figure(.title2)).contentTransition(.numericText())
                        if let change = change(to: selected) {
                            Text(change).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    Text(Fmt.date(selected.date)).font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            Chart(points) { p in
                LineMark(x: .value("Date", p.date), y: .value("Valeur", p.value))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .foregroundStyle(Theme.ink.opacity(0.82))
                PointMark(x: .value("Date", p.date), y: .value("Valeur", p.value))
                    .symbolSize(p.id == selected?.id ? 90 : 24)
                    .foregroundStyle(p.id == selected?.id ? Theme.needle : Theme.ink)
            }
            .chartYScale(domain: (low - margin)...(high + margin))
            .chartXSelection(value: $picked)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: Date.FormatStyle(locale: Fmt.locale).month(.abbreviated).year(.twoDigits))
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { v in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel { if let d = v.as(Double.self) { Text(Fmt.number(d, high < 4 ? 2 : 1)) } }
                }
            }
            .frame(height: 150)
        }
    }

    private func change(to p: SeriesPoint) -> String? {
        guard let i = points.firstIndex(where: { $0.id == p.id }), i > 0 else { return nil }
        let delta = p.value - points[i - 1].value
        return (delta >= 0 ? "+" : "−") + format(abs(delta))
    }
}
