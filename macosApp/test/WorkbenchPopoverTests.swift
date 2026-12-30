import SwiftUI
import XCTest
@testable import Covio

final class WorkbenchPopoverTests: XCTestCase {
    private let size = CGSize(width: 960, height: 629)

    private func frame(_ progress: CGFloat, reduced: Bool = false) -> WorkbenchPopoverFrame {
        WorkbenchPopoverFrame(size: size, anchorWidth: 184, progress: progress, reduceMotion: reduced)
    }

    func testFoldedAndExpandedBoundsClampSpringOvershoot() {
        let closed = frame(0)
        XCTAssertEqual(closed, frame(-0.04))
        XCTAssertEqual(closed.width, 184)
        XCTAssertEqual(closed.height, 0)
        XCTAssertEqual(closed.surfaceOpacity, 0)
        XCTAssertEqual(closed.contentOpacity, 0)

        let open = frame(1)
        XCTAssertEqual(open, frame(1.05))
        XCTAssertEqual(open.width, size.width)
        XCTAssertEqual(open.height, size.height)
        XCTAssertEqual(open.radius, HubMetrics.contentPlateRadius)
        XCTAssertEqual(open.contentOffset, 0)
        XCTAssertEqual(open.contentOpacity, 1)
    }

    func testOpensFromTheTopWithoutResizingContent() {
        var previous = frame(0)
        for step in 1...100 {
            let next = frame(CGFloat(step) / 100)
            XCTAssertGreaterThanOrEqual(next.width, previous.width)
            XCTAssertGreaterThan(next.height, previous.height)
            XCTAssertGreaterThanOrEqual(next.contentOffset, previous.contentOffset)
            XCTAssertGreaterThanOrEqual(next.contentOpacity, previous.contentOpacity)
            XCTAssertLessThanOrEqual(2 * next.radius, next.height)
            XCTAssertLessThanOrEqual(next.contentOpacity, next.surfaceOpacity)
            previous = next
        }
        XCTAssertGreaterThan(frame(0.5).width / size.width, 0.8)
        XCTAssertLessThan(frame(0.5).height, size.height / 2)
        // 内容开始可见时，左右边界已退到页边距之外。
        XCTAssertEqual(frame(0.46).contentOpacity, 0)
        XCTAssertLessThan((size.width - frame(0.46).width) / 2, HubMetrics.panelPadding)
    }

    func testReduceMotionFadesAtFullSize() {
        for p: CGFloat in [0, 0.25, 0.5, 0.75, 1] {
            let state = frame(p, reduced: true)
            XCTAssertEqual(state.width, size.width)
            XCTAssertEqual(state.height, size.height)
            XCTAssertEqual(state.contentOffset, 0)
            XCTAssertEqual(state.surfaceOpacity, p)
            XCTAssertEqual(state.contentOpacity, 1)
        }
    }

    func testPointerFitsTheExistingMenuBarGap() {
        for p: CGFloat in [0.01, 0.2, 0.5, 1] {
            let state = frame(p)
            let rect = CGRect(x: (size.width - state.width) / 2, y: 32, width: state.width,
                              height: state.height + HubMetrics.plateTopInset)
            let shape = WorkbenchPopoverShape(radius: state.radius).path(in: rect)
            XCTAssertGreaterThanOrEqual(shape.boundingRect.minY, rect.minY)
            XCTAssertEqual(shape.boundingRect.maxY, rect.maxY, accuracy: 0.001)
            XCTAssertEqual(shape.boundingRect.midX, size.width / 2, accuracy: 0.001)
            XCTAssertTrue(shape.contains(CGPoint(x: rect.midX, y: rect.minY + 6)))
            XCTAssertFalse(shape.contains(CGPoint(x: rect.midX - 40, y: rect.minY + 6)))
        }
    }

    func testVeryShortScreenAndWideAnchor() {
        let state = WorkbenchPopoverFrame(size: CGSize(width: 120, height: 0),
                                         anchorWidth: 180, progress: 0.5, reduceMotion: false)
        XCTAssertEqual(state.width, 120)
        XCTAssertEqual(state.radius, 0)
        XCTAssertTrue(WorkbenchPopoverShape(radius: state.radius)
            .path(in: CGRect(x: 0, y: 0, width: 120, height: HubMetrics.plateTopInset)).isEmpty)
    }
}
