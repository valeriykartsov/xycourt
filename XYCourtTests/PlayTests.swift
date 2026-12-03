import XCTest
@testable import XYCourt

final class PlayTests: XCTestCase {
    func testGroupProducesOneFrameAndPassFollowsReceiver() throws {
        let play = try Play.sample()
        let frames = try play.frames()
        XCTAssertEqual(frames.count, 6)
        XCTAssertEqual(frames.compactMap(\.owner), [1, 4, 4, 3, 3, 3])
        XCTAssertEqual(frames[1].players[4]?.y, 19)
        let reverse = Array(play.actions[0].members.reversed())
        XCTAssertEqual(try frames[0].applying(reverse), frames[1])
    }

    func testDuplicateActorIsRejected() throws {
        let play = try Play.sample()
        let frames = try play.frames()
        let action = play.actions[0].members[0]
        XCTAssertThrowsError(try frames[0].applying([action, action]))
    }
}
