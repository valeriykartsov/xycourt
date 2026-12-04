import XCTest
@testable import XYCourt

final class CourtGestureTests: XCTestCase {
    private let area = CourtGestureArea(
        bounds: CGRect(x: 10, y: 0, width: 120, height: 224),
        players: [4: CGPoint(x: 25, y: 40), 2: CGPoint(x: 55, y: 40)]
    )

    func testOverlappingTargetsChooseNearestAndBreakTiesByPlayerNumber() {
        XCTAssertEqual(area.player(at: CGPoint(x: 36, y: 40)), 4)
        XCTAssertEqual(area.player(at: CGPoint(x: 42, y: 40)), 2)
        XCTAssertEqual(area.player(at: CGPoint(x: 40, y: 40)), 2)
        XCTAssertEqual(area.player(at: CGPoint(x: 3, y: 18)), 4)
        XCTAssertNil(area.player(at: CGPoint(x: 2, y: 18)))
    }

    func testTapSelectsOriginAndAnEmptyTapClearsSelection() {
        var gesture = CourtGesture()
        let player = CGPoint(x: 38, y: 40)
        let empty = CGPoint(x: 90, y: 90)
        let outside = CGPoint(x: 4, y: 90)

        _ = gesture.begin(at: player, in: area, contacts: 1)
        XCTAssertEqual(gesture.end(at: CGPoint(x: 42, y: 40)), .tap(4))
        _ = gesture.begin(at: empty, in: area, contacts: 1)
        XCTAssertFalse(gesture.isWaitingForHold)
        XCTAssertEqual(gesture.end(at: empty), .tap(nil))
        _ = gesture.begin(at: outside, in: area, contacts: 1)
        XCTAssertNil(gesture.end(at: outside))
    }

    func testDragCancelsHoldAndKeepsOriginalPlayer() {
        var gesture = CourtGesture()
        let start = CGPoint(x: 38, y: 40)
        let across = CGPoint(x: 55, y: 40)
        let beyondCourt = CGPoint(x: 140, y: 230)

        _ = gesture.begin(at: start, in: area, contacts: 1)
        XCTAssertTrue(gesture.isWaitingForHold)
        XCTAssertNil(gesture.move(to: CGPoint(x: 43, y: 40)))
        XCTAssertEqual(gesture.move(to: CGPoint(x: 44, y: 40)), .drag(4, CGPoint(x: 44, y: 40)))
        XCTAssertFalse(gesture.isWaitingForHold)
        XCTAssertNil(gesture.hold())
        XCTAssertEqual(gesture.move(to: across), .drag(4, across))
        XCTAssertEqual(area.clamped(beyondCourt), CGPoint(x: 130, y: 224))
        XCTAssertEqual(gesture.end(at: beyondCourt), .drop(4, beyondCourt))
    }

    func testHoldConsumesTheTouchUntilRelease() {
        var gesture = CourtGesture()
        let start = CGPoint(x: 25, y: 40)
        let end = CGPoint(x: 65, y: 90)

        _ = gesture.begin(at: start, in: area, contacts: 1)
        XCTAssertEqual(gesture.hold(), .hold(4))
        XCTAssertNil(gesture.hold())
        XCTAssertNil(gesture.move(to: end))
        XCTAssertNil(gesture.end(at: end))
    }

    func testSecondContactCancelsPendingHoldAndActiveDrag() {
        var gesture = CourtGesture()
        let first = CGPoint(x: 25, y: 40)
        let second = CGPoint(x: 55, y: 40)

        _ = gesture.begin(at: first, in: area, contacts: 1)
        XCTAssertNil(gesture.begin(at: second, in: area, contacts: 2))
        XCTAssertFalse(gesture.isWaitingForHold)
        XCTAssertNil(gesture.hold())
        XCTAssertNil(gesture.end(at: first))

        _ = gesture.begin(at: first, in: area, contacts: 1)
        XCTAssertEqual(gesture.move(to: second), .drag(4, second))
        XCTAssertEqual(gesture.begin(at: second, in: area, contacts: 2), .clearDrag)
        XCTAssertNil(gesture.move(to: second))
        XCTAssertNil(gesture.end(at: first))

        _ = gesture.begin(at: second, in: area, contacts: 1)
        XCTAssertEqual(gesture.end(at: second), .tap(2))
    }

    func testLargeReleaseAndCancelledTouchDoNotBecomeTaps() {
        var gesture = CourtGesture()
        let start = CGPoint(x: 25, y: 40)

        _ = gesture.begin(at: start, in: area, contacts: 1)
        XCTAssertEqual(gesture.end(at: CGPoint(x: 32, y: 40)), .drop(4, CGPoint(x: 32, y: 40)))
        _ = gesture.begin(at: start, in: area, contacts: 1)
        XCTAssertNil(gesture.cancel())
        XCTAssertNil(gesture.hold())
        XCTAssertNil(gesture.end(at: start))
    }
}
