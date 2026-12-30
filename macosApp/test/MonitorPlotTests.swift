import SwiftUI
import XCTest
@testable import Covio

@MainActor
final class MonitorPlotTests: XCTestCase {
    private func line(_ values: [Double]) -> MonitorTrend.Series {
        .init(values: values, color: .blue)
    }

    func testColdStartRightAlignsWithoutFillingMissingHistory() {
        XCTAssertNil(MonitorPlot.sampleIndex(at: 0.5, count: 2, capacity: 60))
        XCTAssertEqual(MonitorPlot.sampleIndex(at: 58.0 / 59.0, count: 2, capacity: 60), 0)
        XCTAssertEqual(MonitorPlot.sampleIndex(at: 1, count: 2, capacity: 60), 1)
        XCTAssertNil(MonitorPlot.sampleIndex(at: 1, count: 0, capacity: 60))
        XCTAssertNil(MonitorPlot.sampleIndex(at: .nan, count: 2, capacity: 60))
    }

    func testWarmupGrowsContinuouslyThenKeepsAStableStride() {
        let values = (0..<13).map { Double($0) / 20 }
        let graph = MonitorPlot([line(values)], previous: [line(Array(values.dropLast()))], scale: .percent)
        XCTAssertEqual(MonitorPlot.slots(count: 2, capacity: 60), 12)
        XCTAssertEqual(graph.intervals(capacity: 60, compact: false, progress: 0), 11)
        XCTAssertEqual(graph.intervals(capacity: 60, compact: false, progress: 0.5), 11.5)
        XCTAssertEqual(graph.intervals(capacity: 60, compact: false, progress: 1), 12)
        XCTAssertEqual(graph.intervals(capacity: 60, compact: true, progress: 0.5), 59)
        XCTAssertEqual(MonitorPlot.slots(count: 60, capacity: 60), 60)
    }

    func testFirstAndLastFrameMeetAtTheSameMeasuredPoint() {
        let before = [line([0.32, 0.7, 0.1])]
        let after = [line([0.7, 0.1, 0.8])]
        let graph = MonitorPlot(after, previous: before, scale: .percent)
        let trace = graph.traces[0]
        XCTAssertTrue(trace.advances)
        XCTAssertEqual(trace.stroke.boundingRect.minX, -3)
        XCTAssertEqual(trace.stroke.boundingRect.maxX, 0)
        XCTAssertEqual(trace.tip(at: 0), 0.1)
        XCTAssertEqual(trace.tip(at: 0.5) ?? 0, 0.45, accuracy: 0.0001)
        XCTAssertEqual(trace.tip(at: 1), 0.8)
        for tick in 0...120 {
            let v = trace.tip(at: Double(tick) / 120) ?? -1
            XCTAssertTrue((0.1...0.8).contains(v))
        }
    }

    func testMonotoneSegmentsKeepTheirSlopeWithoutOvershootingSpikes() {
        XCTAssertEqual(MonitorPlot.Trace.tangent([0, 0.3, 0.6], 1), 0.3, accuracy: 0.0001)
        XCTAssertEqual(MonitorPlot.Trace.tangent([0.7, 0.9, 0.5], 1), 0)
        XCTAssertEqual(MonitorPlot.Trace.tangent([nil, 1, 2], 1), 0)
        for (start, end) in [(0.5, 0.51), (0.501, 0.05)] {
            let previous = [line([0, 0.9, start])]
            let current = [line([0.9, start, end])]
            let trace = MonitorPlot(current, previous: previous, scale: .percent).traces[0]
            for tick in 0...120 {
                let value = trace.tip(at: Double(tick) / 120) ?? -1
                XCTAssertTrue((min(start, end)...max(start, end)).contains(value))
            }
        }
    }

    func testPercentBoundsAndInvalidHistory() {
        let trace = MonitorPlot([line([-.infinity, -0.1, 0.7, 1.2, .nan])], scale: .percent).traces[0]
        XCTAssertEqual(trace.values, [nil, 0, 0.7, 1, nil])
        XCTAssertNil(trace.tip(at: 1))
    }

    func testResetAndCorrectionsDoNotScroll() {
        XCTAssertTrue(MonitorPlot.Trace.isAppend(from: [2, 3], to: [2, 3, 4]))
        XCTAssertFalse(MonitorPlot.Trace.isAppend(from: [2, 3], to: [2, 4]))
        XCTAssertFalse(MonitorPlot.Trace.isAppend(from: [2, 3], to: []))
        XCTAssertFalse(MonitorPlot.Trace.isAppend(from: [], to: [1]))
    }

    func testReadWriteShareRangeAndUseHeadroom() {
        let graph = MonitorPlot([line([10, 30]), line([300, 500])], scale: .rate)
        XCTAssertEqual(graph.traces[0].domain, graph.traces[1].domain)
        XCTAssertGreaterThan(graph.traces[0].domain.high, 500)
        XCTAssertEqual(graph.traces[0].domain.low, 0)
        XCTAssertEqual(MonitorPlot.Domain.range([501], scale: .rate), graph.traces[0].domain)
        XCTAssertEqual(MonitorPlot.Domain.range([0.1], scale: .percent), .init(low: 0, high: 1))
    }

    func testDifferentUnitsHaveIndependentScalesAndMissingSamplesBreakThePath() {
        let graph = MonitorPlot([
            .init(samples: [1, 2, nil, 3, 1], color: .blue, axis: .watts),
            .init(samples: [42, 43, 44, 43, 42], color: .orange, axis: .temperature)
        ], scale: .watts)
        let trace = graph.traces[0]
        XCTAssertLessThan(trace.domain.high, 4)
        XCTAssertEqual(graph.traces[1].domain, .init(low: 41, high: 45))
        var moves = 0, curves = 0
        trace.stroke.forEach {
            if case .move = $0 { moves += 1 }
            if case .curve = $0 { curves += 1 }
        }
        XCTAssertEqual(moves, 2)
        XCTAssertEqual(curves, 2)
    }
}
