import SwiftUI

/// Compteur kilométrique à rouleaux.
struct OdometerDrums: View {
    var value: Double?

    private var digits: [(digit: Int, leading: Bool)] {
        let n = Int((value ?? 0).rounded())
        let s = String(n)
        let padded = String(repeating: "0", count: max(0, 6 - s.count)) + s
        return padded.enumerated().map { (Int(String($1))!, value == nil || $0 < padded.count - s.count) }
    }

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(digits.enumerated()), id: \.offset) { _, d in
                Text("\(d.digit)")
                    .font(.system(size: 34, weight: .semibold).width(.expanded).monospacedDigit())
                    .foregroundStyle(d.leading ? Theme.OnCluster.track : Theme.OnCluster.primary)
                    .contentTransition(.numericText(value: Double(d.digit)))
                    .frame(maxWidth: 46)
                    .frame(height: 58)
                    .background {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(LinearGradient(colors: [.black.opacity(0.75), .white.opacity(0.09), .black.opacity(0.75)],
                                                 startPoint: .top, endPoint: .bottom))
                    }
            }
            Text("km")
                .font(.figure(.subheadline))
                .foregroundStyle(Theme.OnCluster.secondary)
                .padding(.leading, 5)
        }
        .animation(.snappy(duration: 0.7), value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Compteur")
        .accessibilityValue(value.map(Fmt.km) ?? "aucun relevé")
    }
}

/// Cadran à aiguille : la jauge de l'icône, graduée.
struct Dial: View {
    var value: Double?
    var range: ClosedRange<Double> = 0...12
    var majorStep = 2.0
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let startAngle = 150.0, sweep = 240.0

    private func fraction(_ v: Double) -> Double {
        min(1, max(0, (v - range.lowerBound) / (range.upperBound - range.lowerBound)))
    }

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width / 2, geo.size.height / 1.5)
            let c = CGPoint(x: geo.size.width / 2, y: r)
            ZStack {
                Canvas { ctx, _ in
                    let steps = Int(((range.upperBound - range.lowerBound) / majorStep).rounded()) * 4
                    for i in 0...steps {
                        let major = i % 4 == 0
                        let a = Angle.degrees(startAngle + sweep * Double(i) / Double(steps)).radians
                        func p(_ k: CGFloat) -> CGPoint { CGPoint(x: c.x + cos(a) * r * k, y: c.y + sin(a) * r * k) }
                        var tick = Path()
                        tick.move(to: p(major ? 0.86 : 0.92))
                        tick.addLine(to: p(0.99))
                        ctx.stroke(tick, with: .color(major ? Theme.OnCluster.primary : Theme.OnCluster.primary.opacity(0.35)),
                                   style: StrokeStyle(lineWidth: major ? 2.5 : 1.5, lineCap: .round))
                        if major {
                            let v = range.lowerBound + majorStep * Double(i / 4)
                            ctx.draw(Text(Fmt.number(v)).font(.figure(.caption2, weight: .medium)).foregroundStyle(Theme.OnCluster.secondary), at: p(0.70))
                        }
                    }
                }
                Capsule()
                    .fill(Theme.OnCluster.needle)
                    .frame(width: r * 0.92, height: 4)
                    .offset(x: r * 0.36)
                    .rotationEffect(.degrees(startAngle + sweep * shown))
                    .position(c)
                    .opacity(value == nil ? 0.35 : 1)
                Circle()
                    .fill(Theme.OnCluster.primary)
                    .overlay(Circle().fill(Theme.cluster).padding(5))
                    .frame(width: 20, height: 20)
                    .position(c)
            }
        }
        .aspectRatio(1 / 0.78, contentMode: .fit)
        .onAppear { move() }
        .onChange(of: value) { move() }
        .accessibilityHidden(true)
    }

    private func move() {
        let target = value.map(fraction) ?? 0
        if reduceMotion { shown = target } else {
            withAnimation(.spring(duration: 1.1, bounce: 0.22).delay(0.1)) { shown = target }
        }
    }
}

/// Réglette graduée : la part déjà écoulée d'un intervalle.
struct TickStrip: View {
    var progress: Double
    var count = 30
    var color: Color
    var track = Theme.OnCluster.track

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(Double(i) + 0.5 <= min(1, progress) * Double(count) ? color : track)
                    .frame(width: 3)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Le combiné : le bloc sombre en tête de chaque onglet.
struct ClusterSection<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Section {
            content
                .padding(.horizontal, 20)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity)
                .foregroundStyle(Theme.OnCluster.primary)
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Theme.cluster)
    }
}

struct ClusterFigure: View {
    var label: String
    var value: String

    var body: some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.figure(.callout))
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.OnCluster.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct ClusterFigures: View {
    var items: [(label: String, value: String)]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(items, id: \.label) { ClusterFigure(label: $0.label, value: $0.value) }
        }
    }
}
