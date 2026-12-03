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
        let empty = try PlayJSON.decode(Data(emptyBoardJSON.utf8))
        var session = try PlaySession(play: empty)
        XCTAssertEqual(session.frames, [Frame(players: [:], owner: nil)])
        try session.saveAndExit { saved in
            let data = try PlayJSON.encode(saved)
            let json = try jsonObject(data)
            XCTAssertEqual(json["schemaVersion"] as? Int, 3)
            XCTAssertEqual(json["confirmed"] as? Bool, false)
            XCTAssertTrue(json["owner"] is NSNull)
            XCTAssertTrue(try XCTUnwrap(json["players"] as? [String: Any]).isEmpty)
            XCTAssertTrue(try XCTUnwrap(json["actions"] as? [Any]).isEmpty)
            XCTAssertEqual(try PlayJSON.decode(data).frames(), [Frame(players: [:], owner: nil)])
        }

        let oldJSON = emptyBoardJSON.replacingOccurrences(of: "\"schemaVersion\": 3", with: "\"schemaVersion\": 2")
        XCTAssertThrowsError(try PlayJSON.decode(Data(oldJSON.utf8))) { error in
            XCTAssertEqual(error as? PlayError, .unsupportedSchemaVersion(2))
        }
    }

    func testJSONRoundTripPreservesDemoAndGroupOrder() throws {
        let demo = try BundledPlaySource.load()
        let data = try PlayJSON.encode(demo)
        let json = try jsonObject(data)
        let players = try XCTUnwrap(json["players"] as? [String: [Double]])
        XCTAssertEqual(Set(players.keys), Set(["1", "2", "3", "4", "5"]))
        XCTAssertEqual(players["4"], [7, 15])
        let steps = try XCTUnwrap(json["actions"] as? [[String: Any]])
        let group = try XCTUnwrap(steps.first)
        XCTAssertEqual(group["type"] as? String, "group")
        let members = try XCTUnwrap(group["actions"] as? [[String: Any]])
        XCTAssertEqual(members.compactMap { $0["player"] as? Int }, [4, 2, 1])
        XCTAssertEqual(members[0]["path"] as? [[Double]], [[7, 15], [6, 16], [5.6, 18], [6, 19]])
        XCTAssertEqual(members[2]["type"] as? String, "pass")
        XCTAssertEqual(members[2]["to"] as? Int, 4)
        XCTAssertNil(members[2]["path"])
        XCTAssertEqual(steps.dropFirst().compactMap { $0["type"] as? String },
                       ["dribble", "handoff", "screen", "dribble"])
        XCTAssertEqual(steps[2]["to"] as? Int, 3)

        let originalFrames = try demo.frames()
        XCTAssertEqual(try PlayJSON.decode(data).frames(), originalFrames)
        var reordered = json
        var reorderedSteps = steps
        reorderedSteps[0]["actions"] = Array(members.reversed())
        reordered["actions"] = reorderedSteps
        let reorderedPlay = try PlayJSON.decode(JSONSerialization.data(withJSONObject: reordered))
        XCTAssertEqual(reorderedPlay.actions[0].members.map(\.player), [1, 2, 4])
        let frames = try reorderedPlay.frames()
        XCTAssertEqual(frames, originalFrames)
        XCTAssertEqual(frames[1].owner, 4)
        XCTAssertEqual(frames[1].players[4]?.x, 6)
        XCTAssertEqual(frames[1].players[4]?.y, 19)
    }

    func testJSONRejectsInvalidPositionsAndGroups() throws {
        let json = try jsonObject(PlayJSON.encode(BundledPlaySource.load()))
        let steps = try XCTUnwrap(json["actions"] as? [[String: Any]])
        let members = try XCTUnwrap(steps.first?["actions"] as? [[String: Any]])
        var players = try XCTUnwrap(json["players"] as? [String: [Double]])
        for invalidPosition in [[16.0, 15], [7, 15, 0]] {
            players["4"] = invalidPosition
            var invalid = json
            invalid["players"] = players
            XCTAssertThrowsError(try PlayJSON.decode(JSONSerialization.data(withJSONObject: invalid)))
        }

        var pass = members[2]
        pass["to"] = 6
        let invalidGroups = [
            [members[0]],
            [members[0], members[0]],
            [members[0], pass],
            [members[0], ["type": "group", "actions": members]]
        ]
        for group in invalidGroups {
            var invalid = json
            invalid["actions"] = [["type": "group", "actions": group]]
            XCTAssertThrowsError(try PlayJSON.decode(JSONSerialization.data(withJSONObject: invalid)))
        }
    }

    func testJSONRejectsEncodingInvalidHistory() throws {
        let demo = try BundledPlaySource.load()
        let move = demo.actions[0].members[0]
        let duplicate = try Step(members: [move, move])
        XCTAssertThrowsError(try PlayJSON.encode(demo.appending(duplicate))) { error in
            XCTAssertEqual(error as? PlayError, .invalid)
        }
    }

    private func jsonObject(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func makeSession(from sample: Play) throws -> PlaySession {
        let start = Play(schemaVersion: sample.schemaVersion, court: sample.court,
                         name: sample.name, players: sample.players, owner: sample.owner,
                         confirmed: sample.confirmed, actions: [])
        return try PlaySession(play: start)
    }
}
