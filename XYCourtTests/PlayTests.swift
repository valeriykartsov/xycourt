import XCTest
@testable import XYCourt

final class PlayTests: XCTestCase {
    func testGroupProducesOneFrameAndPassFollowsReceiver() throws {
        let play = try BundledPlaySource.load()
        let frames = try play.frames()
        XCTAssertEqual(frames.count, 6)
        XCTAssertEqual(frames.compactMap(\.owner), [1, 4, 4, 3, 3, 3])
        XCTAssertEqual(frames[1].players[4]?.y, 19)
        let reverse = Array(play.actions[0].members.reversed())
        XCTAssertEqual(try frames[0].applying(reverse), frames[1])
    }

    func testDuplicateActorIsRejected() throws {
        let play = try BundledPlaySource.load()
        let frames = try play.frames()
        let action = play.actions[0].members[0]
        XCTAssertThrowsError(try frames[0].applying([action, action]))
    }

    func testDraftBecomesOneConfirmedStepRegardlessOfMemberOrder() throws {
        let sample = try BundledPlaySource.load()
        let members = sample.actions[0].members
        let expected = try sample.frames()[1]

        for order in [members, Array(members.reversed())] {
            var session = try makeSession(from: sample)
            session.pendingStep = PendingStep(queued: Array(order.dropLast()), current: order.last)
            XCTAssertTrue(session.play.actions.isEmpty)
            XCTAssertEqual(session.frames.count, 1)

            try session.confirmPendingStep()

            XCTAssertEqual(session.play.actions.count, 1)
            XCTAssertEqual(session.play.actions[0].members.count, 3)
            XCTAssertEqual(session.frames.count, 2)
            XCTAssertEqual(session.frames.last, expected)
            XCTAssertEqual(session.frames.last?.owner, 4)
            XCTAssertEqual(session.frames.last?.players[4]?.y, 19)
            XCTAssertNil(session.pendingStep)
        }
    }

    func testInvalidGroupStaysInDraftAndCanBeCancelled() throws {
        let sample = try BundledPlaySource.load()
        var session = try makeSession(from: sample)
        let action = sample.actions[0].members[0]
        session.pendingStep = PendingStep(queued: [action], current: action)
        let initialFrames = session.frames

        XCTAssertThrowsError(try session.confirmPendingStep())
        XCTAssertNotNil(session.pendingStep)
        XCTAssertTrue(session.play.actions.isEmpty)
        XCTAssertEqual(session.frames, initialFrames)

        session.cancelPendingStep()
        XCTAssertNil(session.pendingStep)
        XCTAssertTrue(session.play.actions.isEmpty)
        XCTAssertEqual(session.frames, initialFrames)
    }

    func testSaveAndExitConfirmsOnlyAfterSuccessfulWrite() throws {
        let sample = try BundledPlaySource.load()
        var session = try makeSession(from: sample)
        let members = sample.actions[0].members
        session.pendingStep = PendingStep(queued: Array(members.dropLast()), current: members.last)
        let initialFrames = session.frames

        XCTAssertThrowsError(try session.saveAndExit { candidate in
            XCTAssertEqual(candidate.actions.count, 1)
            throw CocoaError(.fileWriteOutOfSpace)
        })
        XCTAssertEqual(session.pendingStep?.queued.map(\.player), [4, 2])
        XCTAssertEqual(session.pendingStep?.current?.to, 4)
        XCTAssertTrue(session.play.actions.isEmpty)
        XCTAssertEqual(session.frames, initialFrames)

        var saved: Play?
        try session.saveAndExit { saved = $0 }
        XCTAssertEqual(saved?.actions.count, 1)
        XCTAssertEqual(session.play.actions.count, 1)
        XCTAssertEqual(session.frames.last?.owner, 4)
        XCTAssertNil(session.pendingStep)
    }

    func testSaveAndExitSkipsStorageForIncompleteStep() throws {
        let sample = try BundledPlaySource.load()
        var session = try makeSession(from: sample)
        let queued = Array(sample.actions[0].members.dropLast())
        let passWithoutRecipient = Action(type: .pass, player: 1, path: nil, to: nil)
        for current in [nil, passWithoutRecipient] {
            session.pendingStep = PendingStep(queued: queued, current: current)
            XCTAssertThrowsError(try session.saveAndExit { _ in
                XCTFail("An incomplete step must never reach storage")
            })
            XCTAssertEqual(session.pendingStep?.queued.count, 2)
            XCTAssertEqual(session.pendingStep?.current?.player, current?.player)
            XCTAssertTrue(session.play.actions.isEmpty)
            XCTAssertEqual(session.frames.count, 1)
        }
    }

    func testEmptyVersion3BoardIsValidAndVersion2IsRejected() throws {
        let emptyBoardJSON = """
        {
          "schemaVersion": 3,
          "court": {"width": 15, "length": 28, "units": "m", "origin": "top-left"},
          "name": "Пустая доска", "players": {}, "owner": null, "confirmed": false, "actions": []
        }
        """
        let empty = try JSONDecoder().decode(Play.self, from: Data(emptyBoardJSON.utf8))
        var session = try PlaySession(play: empty)
        XCTAssertEqual(session.frames, [Frame(players: [:], owner: nil)])
        var saved: Play?
        try session.saveAndExit { saved = $0 }
        XCTAssertEqual(saved?.schemaVersion, 3)
        XCTAssertEqual(saved?.confirmed, false)

        let oldJSON = emptyBoardJSON.replacingOccurrences(of: "\"schemaVersion\": 3", with: "\"schemaVersion\": 2")
        let old = try JSONDecoder().decode(Play.self, from: Data(oldJSON.utf8))
        XCTAssertThrowsError(try PlaySession(play: old))
    }

    private func makeSession(from sample: Play) throws -> PlaySession {
        let start = Play(schemaVersion: sample.schemaVersion, court: sample.court,
                         name: sample.name, players: sample.players, owner: sample.owner,
                         confirmed: sample.confirmed, actions: [])
        return try PlaySession(play: start)
    }
}
