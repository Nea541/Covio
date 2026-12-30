import SwiftUI

extension EnvironmentValues {
    @Entry var monitorIsVisible = true
    @Entry var monitorSampleInterval = MonitorCadence.pluggedIn
}

/// 横坐标以样本间隔计，最新点是 0。新样本到达时保留滚出左边界的那一点。
struct MonitorPlot {
    struct Domain: Equatable {
        let low: Double
        let high: Double

        static func range(_ values: [Double?], scale: MonitorTrend.Scale) -> Self {
            if scale == .percent { return Self(low: 0, high: 1) }
            let finite = values.compactMap { $0 }.filter(\.isFinite)
            let peak = finite.max() ?? 0
            if scale == .temperature {
                return Self(low: floor((finite.min() ?? 0) - 1), high: ceil(peak + 1))
            }
            // 按四分之一倍频程分档，给峰值留出空间，避免速率图随小幅变化反复缩放。
            let maximum = max(scale == .watts ? 0.1 : 1, peak * 1.05)
            return Self(low: 0, high: exp2(ceil(log2(maximum) * 4) / 4))
        }

        func level(_ value: Double) -> Double {
            min(1, max(0, (value - low) / (high - low)))
        }
    }

    struct Trace {
        let stroke: Path
        let area: Path
        let values: [Double?]
        let oldDomain: Domain
        let domain: Domain
        let advances: Bool
        let peak: Double
        let oldPeak: Double
        private let startSlope: Double

        // 等间距单调三次插值。反向、缺测和端点处取水平切线。
        static func tangent(_ values: [Double?], _ index: Int) -> Double {
            guard index > 0, index + 1 < values.count, let a = values[index - 1],
                  let b = values[index], let c = values[index + 1] else { return 0 }
            let lhs = b - a, rhs = c - b
            guard lhs.isFinite, rhs.isFinite, lhs * rhs > 0 else { return 0 }
            return 2 / (1 / lhs + 1 / rhs)
        }

        init(values: [Double?], previous: [Double?], domain: Domain, oldDomain: Domain) {
            self.values = values
            self.domain = domain
            self.oldDomain = oldDomain
            advances = Self.isAppend(from: previous, to: values)
            var samples = values
            if advances, previous.count == values.count {
                samples.insert(previous[0], at: 0)
            }
            startSlope = Self.tangent(samples, samples.count - 2)
            peak = values.compactMap { $0 }.max() ?? 0
            oldPeak = previous.compactMap { $0 }.max() ?? peak
            // 路径只在换样时生成。线段和面积在缺测处同时断开。
            var line = Path(), fill = Path()
            var start: CGPoint?
            var last: CGPoint?
            func closeArea() {
                guard let start, let last else { return }
                fill.addLine(to: CGPoint(x: last.x, y: 0))
                fill.addLine(to: CGPoint(x: start.x, y: 0))
                fill.closeSubpath()
            }
            for (index, sample) in samples.enumerated() {
                guard let value = sample, value.isFinite else {
                    closeArea()
                    start = nil
                    last = nil
                    continue
                }
                let p = CGPoint(x: Double(index + 1 - samples.count), y: value)
                if let last {
                    let a = CGPoint(x: last.x + 1.0 / 3, y: last.y + Self.tangent(samples, index - 1) / 3)
                    let b = CGPoint(x: p.x - 1.0 / 3, y: p.y - Self.tangent(samples, index) / 3)
                    line.addCurve(to: p, control1: a, control2: b)
                    fill.addCurve(to: p, control1: a, control2: b)
                } else {
                    start = p
                    line.move(to: p)
                    fill.move(to: p)
                }
                last = p
            }
            closeArea()
            stroke = line
            area = fill
        }

        static func isAppend(from old: [Double?], to new: [Double?]) -> Bool {
            guard !old.isEmpty, new.count > 1,
                  new.count == old.count || new.count == old.count + 1 else { return false }
            return old.suffix(new.count - 1).elementsEqual(new.dropLast())
        }

        func tip(at progress: Double) -> Double? {
            guard let last = values.last, let newest = last, newest.isFinite else { return nil }
            guard advances, progress < 1, let prior = values[values.count - 2], prior.isFinite else {
                return newest
            }
            let p = progress
            return prior + (newest - prior) * p * p * (3 - 2 * p) + startSlope * p * (1 - p) * (1 - p)
        }
    }

    let traces: [Trace]
    private let previousCount: Int

    /// 少量样本从右侧起画。窗口扩展时同一批历史点的位置也连续变化。
    static func slots(count: Int, capacity: Int) -> Int {
        min(capacity, max(12, count))
    }

    func intervals(capacity: Int, compact: Bool, progress: Double) -> Double {
        guard !compact, let first = traces.first else { return Double(max(1, capacity - 1)) }
        let current = Self.slots(count: first.values.count, capacity: capacity)
        let prior = first.advances ? Self.slots(count: previousCount, capacity: capacity) : current
        return max(1, Double(prior - 1) + Double(current - prior) * progress)
    }

    init(_ series: [MonitorTrend.Series], previous: [MonitorTrend.Series] = [], scale: MonitorTrend.Scale) {
        previousCount = previous.first?.values.count ?? 0
        let shared = Domain.range(series.flatMap(\.values), scale: scale)
        let old = Domain.range(previous.flatMap(\.values), scale: scale)
        traces = series.enumerated().map { index, item in
            func plotValues(_ input: [Double?]) -> [Double?] {
                guard scale == .percent else { return input }
                return input.map { $0.map { min(1, max(0, $0)) } }
            }
            let prior = previous.indices.contains(index) ? plotValues(previous[index].values) : []
            return Trace(values: plotValues(item.values), previous: prior,
                         domain: item.axis.map { Domain.range(item.values, scale: $0) } ?? shared,
                         oldDomain: item.axis.map { Domain.range(prior, scale: $0) } ?? old)
        }
    }

    static func sampleIndex(at position: Double, count: Int, capacity: Int) -> Int? {
        guard position.isFinite, count > 0 else { return nil }
        let index = Double(count - 1) - (1 - position) * Double(max(1, capacity - 1))
        guard index >= -0.5 else { return nil }
        return min(count - 1, max(0, Int(min(Double(count - 1), index).rounded())))
    }
}

struct MonitorTrend: View {
    struct Series: Equatable {
        let values: [Double?]
        let color: Color
        let axis: Scale?

        init(values: [Double], color: Color) {
            self.values = values.map { $0.isFinite ? $0 : nil }
            self.color = color
            axis = nil
        }

        init(samples: [Double?], color: Color, axis: Scale) {
            values = samples.map { $0.flatMap { $0.isFinite ? $0 : nil } }
            self.color = color
            self.axis = axis
        }
    }

    enum Scale {
        case percent, rate, temperature, watts

        func format(_ value: Double) -> String {
            switch self {
            case .percent: MonitorFormat.percent(value)
            case .rate: MonitorFormat.rate(value)
            case .temperature: MonitorFanFormat.temperature(value)
            case .watts: MonitorPowerFormat.watts(value)
            }
        }
    }

    let series: [Series]
    var scale: Scale = .rate
    var capacity = 60
    var interval: TimeInterval?
    @Environment(\.monitorIsVisible) private var visible
    @Environment(\.monitorSampleInterval) private var cadence
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @Environment(\.colorScheme) private var scheme
    @State private var inspected: [Series]?
    @State private var cursor: Int?
    @State private var previous: [Series] = []
    @State private var sequence = 0.0

    static func index(_ position: CGFloat, count: Int) -> Int {
        MonitorPlot.sampleIndex(at: position, count: count, capacity: count) ?? 0
    }

    var body: some View {
        let current = inspected ?? series
        let canAnimate = visible && !reduceMotion && inspected == nil
        let plot = MonitorPlot(current, previous: canAnimate ? previous : [], scale: scale)
        let slots = MonitorPlot.slots(count: current.first?.values.count ?? 0, capacity: capacity)
        let duration = interval ?? cadence
        let running = canAnimate && plot.traces.contains(where: \.advances)
        let compact = scale == .watts || scale == .temperature
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack {
                MonitorPlotCanvas(
                    plot: plot, colors: current.map(\.color), capacity: capacity, compact: compact,
                    dark: scheme == .dark, differentiate: differentiate, cursor: cursor,
                    target: sequence, phase: sequence
                )
                .animation(running ? .linear(duration: min(duration, 1)) : nil, value: sequence)
                if let cursor, let first = current.first {
                    readout(current, index: cursor)
                        .frame(maxWidth: .infinity, maxHeight: .infinity,
                               alignment: cursor < first.values.count - slots / 2 ? .topTrailing : .topLeading)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard !compact, let first = current.first else { return }
                switch phase {
                case .active(let location):
                    let position = (location.x - 5) / max(1, width - 10)
                    let next = MonitorPlot.sampleIndex(at: position, count: first.values.count, capacity: slots)
                    if next == nil { inspected = nil }
                    else if inspected == nil { inspected = series }
                    if next != cursor { cursor = next }
                case .ended:
                    inspected = nil
                    cursor = nil
                }
            }
        }
        .onChange(of: series) { old, _ in
            previous = old
            sequence += 1
        }
        .onChange(of: visible) { _, _ in
            previous = []
            inspected = nil
            cursor = nil
        }
        .onDisappear { inspected = nil; cursor = nil }
        .accessibilityHidden(true)
    }

    private func readout(_ lines: [Series], index: Int) -> some View {
        HStack(spacing: 9) {
            ForEach(lines.indices, id: \.self) { i in
                let line = lines[i]
                if line.values.indices.contains(index), let value = line.values[index], value.isFinite {
                    HStack(spacing: 3) {
                        if lines.count > 1 {
                            Image(systemName: i == 0 ? "arrow.down" : "arrow.up").foregroundStyle(line.color)
                        }
                        Text(scale.format(value))
                    }
                }
            }
        }
        .font(.caption.weight(.semibold)).monospacedDigit()
        .padding(.vertical, 3).padding(.horizontal, 7)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .allowsHitTesting(false)
    }
}

private struct MonitorPlotCanvas: View, Animatable {
    let plot: MonitorPlot
    let colors: [Color]
    let capacity: Int
    let compact: Bool
    let dark: Bool
    let differentiate: Bool
    let cursor: Int?
    let target: Double
    nonisolated var phase: Double
    nonisolated var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let pad: CGFloat = compact ? 3 : 5
            let width = max(1, size.width - 2 * pad)
            let height = max(1, size.height - 2 * pad)
            let right = pad + width, bottom = pad + height
            let progress = min(1, max(0, 1 + phase - target))
            let step = width / plot.intervals(capacity: capacity, compact: compact, progress: progress)
            if !compact {
                var rules = Path()
                for i in 0...2 {
                    let y = pad + height * CGFloat(i) / 2
                    rules.move(to: CGPoint(x: pad, y: y))
                    rules.addLine(to: CGPoint(x: right, y: y))
                }
                context.stroke(rules, with: .color(.secondary.opacity(dark ? 0.19 : 0.14)),
                               style: StrokeStyle(lineWidth: 0.6, dash: [2, 3]))
            }
            var clip = Path()
            clip.addRect(CGRect(x: pad, y: 0, width: width, height: size.height))
            var graph = context
            graph.clip(to: clip)
            for (i, line) in plot.traces.enumerated() {
                let color = colors[i]
                let t = line.advances ? progress : 1
                let blend = t * t * (3 - 2 * t)
                let low = line.oldDomain.low * (1 - blend) + line.domain.low * blend
                let high = line.oldDomain.high * (1 - blend) + line.domain.high * blend
                let factor = height / max(0.001, high - low)
                let transform = CGAffineTransform(a: step, b: 0, c: 0, d: -factor,
                                                  tx: right + (1 - t) * step, ty: bottom + low * factor)
                if !compact {
                    let peak = line.oldPeak * (1 - blend) + line.peak * blend
                    let top = max(pad, bottom - max(height * 0.3, (peak - low) * factor))
                    graph.fill(line.area.applying(transform), with: .linearGradient(
                        Gradient(colors: [color.opacity(dark ? 0.29 : 0.22), color.opacity(0.018)]),
                        startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
                }
                graph.stroke(line.stroke.applying(transform), with: .color(color), style: StrokeStyle(
                    lineWidth: compact ? 1.55 : 2, lineCap: .round, lineJoin: .round,
                    dash: differentiate && i == 1 ? [4, 3] : []
                ))
                if let value = line.tip(at: t) {
                    let point = CGPoint(x: right, y: bottom - (value - low) * factor)
                    marker(&context, at: point, color: color, selected: false)
                }
            }
            if let cursor, let first = plot.traces.first {
                let x = right - CGFloat(first.values.count - cursor - 1) * step
                var guide = Path()
                guide.move(to: CGPoint(x: x, y: pad))
                guide.addLine(to: CGPoint(x: x, y: bottom))
                context.stroke(guide, with: .color(.secondary.opacity(0.65)), lineWidth: 1)
                for (i, line) in plot.traces.enumerated() {
                    if line.values.indices.contains(cursor), let value = line.values[cursor], value.isFinite {
                        marker(&context, at: CGPoint(x: x, y: bottom - height * line.domain.level(value)),
                               color: colors[i], selected: true)
                    }
                }
            }
        }
    }

    private func marker(_ context: inout GraphicsContext, at point: CGPoint, color: Color, selected: Bool) {
        let radius: CGFloat = selected ? 3.6 : compact ? 1.95 : 2.7
        func dot(_ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2))
        }
        if !compact && !selected {
            context.fill(dot(radius + 2.2), with: .color(color.opacity(0.14)))
        }
        context.fill(dot(radius + (selected ? 1.5 : 0.95)), with: .color(MacTheme.surface))
        context.fill(dot(radius), with: .color(color))
    }
}
