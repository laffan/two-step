import Charts
import SwiftUI

/// A day of steps as a bar graph, with two handles that pick out a stretch of
/// the day. Handles snap to bucket edges. Drag a handle to resize the range,
/// drag the shaded band to slide it, double-tap to select the whole day.
struct StepChart: View {
    let buckets: [StepBucket]
    let dayStart: Date
    let dayEnd: Date
    @Binding var lower: Int
    @Binding var upper: Int

    /// Selection when a band drag started.
    @State private var panOrigin: (lower: Int, upper: Int)?

    private var count: Int { max(buckets.count, 1) }

    /// Space left between neighbouring bars: a fifth of each bar's slot.
    private var barGap: TimeInterval { TimeInterval(StepStore.bucketMinutes * 60) * 0.2 }

    private var yMax: Int {
        max(buckets.map(\.steps).max() ?? 0, 100)
    }

    var body: some View {
        Chart {
            ForEach(buckets) { bucket in
                BarMark(
                    xStart: .value("Start", bucket.start.addingTimeInterval(barGap / 2)),
                    xEnd: .value("End", bucket.end.addingTimeInterval(-barGap / 2)),
                    y: .value("Steps", bucket.steps)
                )
                .cornerRadius(1)
                .foregroundStyle(isSelected(bucket) ? Theme.accent : Color.primary.opacity(0.22))
            }

            // Baseline the bars stand on.
            RuleMark(y: .value("Zero", 0))
                .lineStyle(StrokeStyle(lineWidth: 1))
                .foregroundStyle(Color.primary.opacity(0.12))
        }
        .chartXScale(domain: dayStart...dayEnd)
        .chartYScale(domain: 0...Double(yMax) * 1.08)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                AxisGridLine()
                    .foregroundStyle(Color.primary.opacity(0.08))
                AxisValueLabel(format: .dateTime.hour())
                    .foregroundStyle(.secondary)
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plotAnchor = proxy.plotFrame {
                    let plot = geometry[plotAnchor]
                    let start = plot.minX + (proxy.position(forX: dayStart) ?? 0)
                    let end = plot.minX + (proxy.position(forX: dayEnd) ?? plot.width)
                    selectionOverlay(plot: plot, startX: start, endX: end)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: lower)
        .sensoryFeedback(.selection, trigger: upper)
        .onTapGesture(count: 2) {
            withAnimation(.snappy) {
                lower = 0
                upper = count
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Steps chart")
        .accessibilityValue("\(selectedStepsText) steps selected")
    }

    // MARK: Selection overlay

    @ViewBuilder
    private func selectionOverlay(plot: CGRect, startX: CGFloat, endX: CGFloat) -> some View {
        let width = max(endX - startX, 1)
        let step = width / CGFloat(count)
        let lowerX = startX + CGFloat(lower) * step
        let upperX = startX + CGFloat(upper) * step

        ZStack(alignment: .topLeading) {
            // Shaded band between the handles; drag it to slide the range.
            Rectangle()
                .fill(Theme.accent.opacity(0.08))
                .frame(width: max(upperX - lowerX, 0), height: plot.height)
                .position(x: (lowerX + upperX) / 2, y: plot.midY)
                .gesture(panGesture(step: step))

            handle(x: lowerX, plot: plot)
                .gesture(handleGesture(isLower: true, startX: startX, step: step))
            handle(x: upperX, plot: plot)
                .gesture(handleGesture(isLower: false, startX: startX, step: step))
        }
        .coordinateSpace(.named("stepChart"))
    }

    private func handle(x: CGFloat, plot: CGRect) -> some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(Color.primary)
                .frame(width: 1.5, height: plot.height)
            Circle()
                .fill(Color.primary)
                .frame(width: 12, height: 12)
                .offset(y: -6)
        }
        .frame(width: 44, height: plot.height + 12, alignment: .top)
        .contentShape(Rectangle())
        .position(x: x, y: plot.midY)
    }

    // MARK: Gestures

    private func handleGesture(isLower: Bool, startX: CGFloat, step: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("stepChart"))
            .onChanged { value in
                let raw = Int(((value.location.x - startX) / step).rounded())
                if isLower {
                    lower = min(max(raw, 0), upper - 1)
                } else {
                    upper = max(min(raw, count), lower + 1)
                }
            }
    }

    private func panGesture(step: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("stepChart"))
            .onChanged { value in
                let origin = panOrigin ?? (lower, upper)
                if panOrigin == nil { panOrigin = origin }
                let span = origin.upper - origin.lower
                var shift = Int((value.translation.width / step).rounded())
                shift = min(max(shift, -origin.lower), count - origin.upper)
                lower = origin.lower + shift
                upper = lower + span
            }
            .onEnded { _ in
                panOrigin = nil
            }
    }

    // MARK: Helpers

    private func isSelected(_ bucket: StepBucket) -> Bool {
        bucket.index >= lower && bucket.index < upper
    }

    private var selectedStepsText: String {
        buckets.filter(isSelected).reduce(0) { $0 + $1.steps }.stepsText
    }
}
