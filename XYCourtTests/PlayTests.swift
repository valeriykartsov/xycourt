import XCTest
@testable import XYCourt

final class PlayTests: XCTestCase {
    func testReplacingFirstMemberOfLastGroupKeepsOrderAndFrameCount() throws {
        let demo = try BundledPlaySource.load()
        let group = try XCTUnwrap(demo.actions.first)
        let original = demo.withActions([group])
        var session = try PlaySession(play: original)
        let start = try XCTUnwrap(session.frames.first?.players[4])
        let end = try XCTUnwrap(Position(x: 7, y: 19))

        try session.beginLastStepEdit(at: 1, player: 4)
        XCTAssertFalse(try XCTUnwrap(session.pendingStep).canAddParallel)
        try session.reviseMovement(path: [start, end])
        XCTAssertEqual(try PlayJSON.encode(session.play), try PlayJSON.encode(original))
        try session.confirmPendingStep()

        XCTAssertEqual(session.frames.count, 2)
        XCTAssertEqual(session.play.actions.count, 1)
        XCTAssertEqual(session.play.actions.first?.members.map(\.player), [4, 2, 1])
        XCTAssertEqual(session.frames.last?.players[4], end)
        XCTAssertEqual(session.frames.last?.owner, 4)
        let decoded = try PlayJSON.decode(PlayJSON.encode(session.play))
        XCTAssertEqual(decoded.actions.first?.members.map(\.player), [4, 2, 1])
        XCTAssertEqual(try decoded.frames(), session.frames)
    }

    func testRevisingLastPassUsesInputOwnerAndCancelKeepsConfirmedHistory() throws {
        let demo = try BundledPlaySource.load()
        let group = try XCTUnwrap(demo.actions.first)
        let original = demo.withActions([group])
        var session = try PlaySession(play: original)
        let frames = session.frames

        try session.beginLastStepEdit(at: 1, player: 1)
        XCTAssertEqual(session.pendingInputFrame, frames[0])
        try session.chooseTransferRecipient(2)
        session.cancelPendingStep()
        XCTAssertEqual(session.frames, frames)
        XCTAssertEqual(try PlayJSON.encode(session.play), try PlayJSON.encode(original))

        try session.beginLastStepEdit(at: 1, player: 1)
        try session.chooseTransferRecipient(2)
        try session.confirmPendingStep()
        XCTAssertEqual(session.frames.count, 2)
        XCTAssertEqual(session.frames.last?.owner, 2)
        XCTAssertEqual(session.frames.last?.players[2], frames[1].players[2])
    }

    func testInvalidLastHandoffEditKeepsTheDraftAndHistory() throws {
        let demo = try BundledPlaySource.load()
        let original = demo.withActions(Array(demo.actions.prefix(3)))
        var session = try PlaySession(play: original)
        let frames = session.frames

        try session.beginLastStepEdit(at: 3, player: 4)
        XCTAssertThrowsError(try session.chooseTransferRecipient(1))
        XCTAssertEqual(session.pendingStep?.current?.to, 3)
        XCTAssertEqual(session.frames, frames)
        XCTAssertEqual(try PlayJSON.encode(session.play), try PlayJSON.encode(original))
    }

    func testHistoryCommandsRejectEarlyFramesSetupAndAnOpenDraft() throws {
        let demo = try BundledPlaySource.load()
        var session = try PlaySession(play: demo)
        let frames = session.frames
        XCTAssertThrowsError(try session.beginLastStepEdit(at: 1, player: 4))
        XCTAssertThrowsError(try session.removeLastStep(at: 1))
        XCTAssertThrowsError(try session.beginLastStepEdit(at: 5, player: 4))

        try session.beginLastStepEdit(at: 5, player: 3)
        XCTAssertThrowsError(try session.removeLastStep(at: 5))
        XCTAssertThrowsError(try session.beginLastStepEdit(at: 5, player: 3))
        XCTAssertNotNil(session.pendingStep)
        XCTAssertEqual(session.frames, frames)

        var setupOnly = try makeSession(from: demo)
        XCTAssertThrowsError(try setupOnly.removeLastStep(at: 0))
        XCTAssertThrowsError(try setupOnly.beginLastStepEdit(at: 0, player: 1))
        XCTAssertEqual(setupOnly.frames, [frames[0]])
    }

    func testIncompleteSetupKeepsTheDraftAndEmptyDocument() throws {
        let sample = try BundledPlaySource.load()
        var session = try PlaySession.newBoard(court: sample.court)
        let position = try XCTUnwrap(Position(x: 0, y: 28))
        XCTAssertNil(Position(x: 15.1, y: 28))
        session.place(0, at: position)
        session.place(1, at: position)
        session.assignBall(to: 2)
        XCTAssertNil(session.setupDraft?.frame.owner)

        session.assignBall(to: 1)
        XCTAssertThrowsError(try session.confirmSetup())
        XCTAssertEqual(session.setupDraft?.frame, Frame(players: [1: position], owner: 1))
        XCTAssertFalse(session.play.confirmed)
        XCTAssertEqual(session.frames, [Frame(players: [:], owner: nil)])

        var withoutBall = try PlaySession.newBoard(court: sample.court)
        for id in SetupDraft.playerNumbers { withoutBall.place(id, at: position) }
        XCTAssertEqual(withoutBall.setupDraft?.canConfirm, false)
        XCTAssertThrowsError(try withoutBall.confirmSetup())
    }

    func testSetupReplacesBallOwnerAndMovesAPlacedPlayer() throws {
        let sample = try BundledPlaySource.load()
        var session = try PlaySession.newBoard(court: sample.court)
        let first = try XCTUnwrap(Position(x: 2, y: 4))
        let next = try XCTUnwrap(Position(x: 15, y: 28))
        session.place(1, at: first)
        session.place(5, at: first)
        session.assignBall(to: 1)
        session.assignBall(to: 5)
        session.place(5, at: next)
        XCTAssertEqual(session.setupDraft?.frame, Frame(players: [1: first, 5: next], owner: 5))
    }

    func testSetupConfirmationCreatesOnlyTheStartingFrameAndRoundTrips() throws {
        let sample = try BundledPlaySource.load()
        var session = try PlaySession.newBoard(court: sample.court)
        for id in SetupDraft.playerNumbers.reversed() {
            session.place(id, at: try XCTUnwrap(Position(x: Double(id), y: 14)))
        }
        session.assignBall(to: 3)
        let startingFrame = try XCTUnwrap(session.setupDraft?.frame)
        XCTAssertEqual(session.setupDraft?.canConfirm, true)
        try session.confirmSetup()

        XCTAssertTrue(session.play.confirmed)
        XCTAssertTrue(session.play.actions.isEmpty)
        XCTAssertNil(session.setupDraft)
        XCTAssertEqual(session.frames, [startingFrame])
        let data = try PlayJSON.encode(session.play)
        XCTAssertEqual(try PlayJSON.decode(data).frames(), [startingFrame])
        XCTAssertThrowsError(try session.confirmSetup())
        XCTAssertEqual(session.frames, [startingFrame])
    }

    func testMovementAndDribbleUseLatestFrameAndCommitOneStepEach() throws {
        let sample = try BundledPlaySource.load()
        var session = try PlaySession(play: sample)
        let originalFrames = session.frames
        let initial = try XCTUnwrap(originalFrames.last)
        let moveStart = try XCTUnwrap(initial.players[2])
        let moveEnd = try XCTUnwrap(Position(x: 15, y: 28))

        try session.draftMovement(by: 2, along: [moveStart, moveEnd])
        XCTAssertEqual(session.pendingStep?.current?.type, .move)
        XCTAssertEqual(session.frames, originalFrames)
        XCTAssertEqual(session.play.actions.count, sample.actions.count)

        try session.confirmPendingStep()
        XCTAssertNil(session.pendingStep)
        XCTAssertEqual(session.frames.count, originalFrames.count + 1)
        XCTAssertEqual(session.frames.last?.players[2], moveEnd)
        XCTAssertEqual(session.frames.last?.owner, 3)

        let dribbleStart = try XCTUnwrap(session.frames.last?.players[3])
        let dribbleEnd = try XCTUnwrap(Position(x: 0, y: 0))
        try session.draftMovement(by: 3, along: [dribbleStart, dribbleEnd])
        XCTAssertEqual(session.pendingStep?.current?.type, .dribble)
        try session.confirmPendingStep()
        try session.confirmPendingStep()
        XCTAssertEqual(session.frames.count, originalFrames.count + 2)
        XCTAssertEqual(session.frames.last?.players[3], dribbleEnd)
        XCTAssertEqual(session.frames.last?.owner, 3)
        XCTAssertEqual(try PlayJSON.decode(PlayJSON.encode(session.play)).frames(), session.frames)
    }

    func testInvalidMovementAndCancellationLeaveHistoryIntact() throws {
        let sample = try BundledPlaySource.load()
        var session = try PlaySession(play: sample)
        let originalFrames = session.frames
        let start = try XCTUnwrap(originalFrames.last?.players[2])
        let end = try XCTUnwrap(Position(x: 10, y: 12))
        XCTAssertThrowsError(try session.draftMovement(by: 2, along: [end, start]))
        XCTAssertThrowsError(try session.draftMovement(by: 2, along: [start, start]))
        XCTAssertNil(session.pendingStep)

        try session.draftMovement(by: 2, along: [start, end])
        XCTAssertThrowsError(try session.draftMovement(by: 2, along: [start, start]))
        XCTAssertEqual(session.pendingStep?.current?.path, [start, end])
        session.cancelPendingStep()
        try session.confirmPendingStep()
        XCTAssertNil(session.pendingStep)
        XCTAssertEqual(session.frames, originalFrames)
        XCTAssertEqual(session.play.actions.count, sample.actions.count)
    }

    func testRevisedScreenKeepsQueuedOrderAndRoundTripsInJSON() throws {
        let sample = try BundledPlaySource.load()
        var session = try makeSession(from: sample)
        let members = sample.actions[0].members
        let queued = members.filter { $0.player != 4 }.reversed()
        session.pendingStep = PendingStep(queued: Array(queued), current: members.first { $0.player == 4 })
        let start = try XCTUnwrap(session.frames.last?.players[4])
        let bend = try XCTUnwrap(Position(x: 5, y: 16))
        let end = try XCTUnwrap(Position(x: 5, y: 20))
        let originalFrames = session.frames

        try session.reviseMovement(path: [start, bend, end], type: .screen)
        try session.reviseMovement(type: .move)
        try session.reviseMovement(type: .screen)
        XCTAssertThrowsError(try session.reviseMovement(path: [end, start]))
        XCTAssertThrowsError(try session.reviseMovement(type: .pass))
        XCTAssertEqual(session.pendingStep?.current?.path, [start, bend, end])
        XCTAssertEqual(session.pendingStep?.current?.type, .screen)
        XCTAssertEqual(session.frames, originalFrames)
        XCTAssertTrue(session.play.actions.isEmpty)

        try session.confirmPendingStep()
        let stored = try PlayJSON.decode(PlayJSON.encode(session.play))
        XCTAssertEqual(stored.actions.count, 1)
        XCTAssertEqual(stored.actions[0].members.map(\.player), [1, 2, 4])
        XCTAssertEqual(stored.actions[0].members.last?.type, .screen)
        XCTAssertEqual(stored.actions[0].members.last?.path, [start, bend, end])
        XCTAssertEqual(session.frames.count, 2)
        XCTAssertEqual(session.frames.last?.players[4], end)
        XCTAssertEqual(session.frames.last?.owner, 4)
        XCTAssertEqual(try stored.frames(), session.frames)
    }

    func testDribbleRouteCanBeRevisedAndCancelledButCannotBecomeScreen() throws {
        let sample = try BundledPlaySource.load()
        var session = try PlaySession(play: sample)
        let originalFrames = session.frames
        let start = try XCTUnwrap(originalFrames.last?.players[3])
        let end = try XCTUnwrap(Position(x: 15, y: 28))
        let movedEnd = try XCTUnwrap(Position(x: 0, y: 28))
        try session.draftMovement(by: 3, along: [start, end])
        try session.reviseMovement(path: [start, movedEnd])
        XCTAssertThrowsError(try session.reviseMovement(path: [start, start]))
        XCTAssertThrowsError(try session.reviseMovement(type: .screen))
        XCTAssertEqual(session.pendingStep?.current?.type, .dribble)
        XCTAssertEqual(session.pendingStep?.current?.path, [start, movedEnd])

        session.cancelPendingStep()
        try session.confirmPendingStep()
        XCTAssertEqual(session.frames, originalFrames)
        XCTAssertEqual(session.play.actions.count, sample.actions.count)
    }

    func testPassRecipientCanChangeBeforeOneStepIsConfirmedAndRoundTripped() throws {
        let sample = try BundledPlaySource.load()
        var session = try makeSession(from: sample)
        let start = try XCTUnwrap(session.frames.last)
        try session.beginTransfer(by: 1)
        XCTAssertNil(session.pendingStep?.current?.to)
        XCTAssertThrowsError(try session.confirmPendingStep())

        try session.chooseTransferRecipient(4)
        XCTAssertEqual(session.pendingStep?.current?.to, 4)
        try session.chooseTransferRecipient(2)
        XCTAssertEqual(session.pendingStep?.current?.to, 2)
        XCTAssertEqual(session.frames, [start])
        XCTAssertTrue(session.play.actions.isEmpty)

        try session.confirmPendingStep()
        try session.confirmPendingStep()
        XCTAssertNil(session.pendingStep)
        XCTAssertEqual(session.frames, [start, Frame(players: start.players, owner: 2)])
        let document = try PlayJSON.decode(PlayJSON.encode(session.play))
        XCTAssertEqual(document.actions.count, 1)
        let pass = try XCTUnwrap(document.actions.first?.members.first)
        XCTAssertEqual(pass.type, .pass)
        XCTAssertEqual(pass.player, 1)
        XCTAssertEqual(pass.to, 2)
        XCTAssertNil(pass.path)
        XCTAssertEqual(try document.frames(), session.frames)

        XCTAssertThrowsError(try session.beginTransfer(by: 1))
        XCTAssertNoThrow(try session.beginTransfer(by: 2))
    }

    func testInvalidPassChoicesAndCancellationPreserveTheCurrentFrame() throws {
        let sample = try BundledPlaySource.load()
        var empty = try PlaySession.newBoard(court: sample.court)
        XCTAssertThrowsError(try empty.beginTransfer(by: 1))
        XCTAssertNil(empty.pendingStep)

        var session = try makeSession(from: sample)
        let frames = session.frames
        XCTAssertThrowsError(try session.beginTransfer(by: 2))
        XCTAssertThrowsError(try session.chooseTransferRecipient(4))
        XCTAssertNil(session.pendingStep)

        try session.beginTransfer(by: 1)
        try session.chooseTransferRecipient(4)
        XCTAssertThrowsError(try session.beginTransfer(by: 1))
        for invalid in [1, 6] {
            XCTAssertThrowsError(try session.chooseTransferRecipient(invalid))
            XCTAssertEqual(session.pendingStep?.current?.to, 4)
        }
        session.cancelPendingStep()
        try session.confirmPendingStep()
        XCTAssertNil(session.pendingStep)
        XCTAssertEqual(session.frames, frames)
        XCTAssertTrue(session.play.actions.isEmpty)
    }

    func testGroupProducesOneFrameAndPassFollowsReceiver() throws {
        let play = try BundledPlaySource.load()
        let frames = try play.frames()
        XCTAssertEqual(frames.count, 6)
        XCTAssertEqual(frames.compactMap(\.owner), [1, 4, 4, 3, 3, 3])

        var positions: [Int: [Double]] = [
            1: [4, 23], 2: [12, 20], 3: [12, 9.9], 4: [7, 15], 5: [4, 4]
        ]
        XCTAssertEqual(frames[0].players.mapValues { [$0.x, $0.y] }, positions)

        positions[2] = [12, 14]
        positions[4] = [6, 19]
        XCTAssertEqual(frames[1].players.mapValues { [$0.x, $0.y] }, positions)

        positions[4] = [10.5, 8.8]
        XCTAssertEqual(frames[2].players.mapValues { [$0.x, $0.y] }, positions)
        XCTAssertEqual(frames[3].players, frames[2].players)

        positions[5] = [8.8, 5.8]
        XCTAssertEqual(frames[4].players.mapValues { [$0.x, $0.y] }, positions)

        positions[3] = [8, 3]
        XCTAssertEqual(frames[5].players.mapValues { [$0.x, $0.y] }, positions)
    }

    func testHistoryRejectsPathStartingAtOldPosition() throws {
        let sample = try BundledPlaySource.load()
        let group = sample.actions[0]
        let staleMove = try XCTUnwrap(group.members.first { $0.player == 2 })
        let start = try makeSession(from: sample).play
        let history = try start.appending(group).appending(Step(members: [staleMove]))

        XCTAssertThrowsError(try history.frames()) { error in
            XCTAssertEqual(error as? PlayError, .invalid)
        }
    }

    func testReceiverCannotDribbleInSameStepAsPass() throws {
        let sample = try BundledPlaySource.load()
        let frame = try XCTUnwrap(sample.frames().first)
        let group = sample.actions[0].members
        let move = try XCTUnwrap(group.first { $0.player == 4 })
        let pass = try XCTUnwrap(group.first { $0.type == .pass })
        let dribble = Action(type: .dribble, player: 4, path: move.path, to: nil)

        for order in [[pass, dribble], [dribble, pass]] {
            XCTAssertThrowsError(try frame.applying(order)) { error in
                XCTAssertEqual(error as? PlayError, .invalid)
            }
        }
    }

    func testHandoffFiltersRecipientsAndCommitsOneFrame() throws {
        let sample = try BundledPlaySource.load()
        var session = try makeSession(from: sample)
        XCTAssertThrowsError(try session.beginTransfer(by: 1, type: .handoff))
        XCTAssertNil(session.pendingStep)

        session = try PlaySession.newBoard(court: sample.court)
        for (id, x) in [1: 4.0, 2: 6.0, 3: 3.0, 4: 6.01, 5: 10.0] {
            session.place(id, at: try XCTUnwrap(Position(x: x, y: 20)))
        }
        session.assignBall(to: 1)
        try session.confirmSetup()
        let start = try XCTUnwrap(session.frames.last)
        try session.beginTransfer(by: 1, type: .handoff)
        let action = try XCTUnwrap(session.pendingStep?.current)
        XCTAssertEqual(start.recipients(for: action), [2, 3])
        XCTAssertThrowsError(try session.confirmPendingStep())
        try session.chooseTransferRecipient(3)
        XCTAssertThrowsError(try session.chooseTransferRecipient(4))
        XCTAssertEqual(session.pendingStep?.current?.to, 3)
        session.cancelPendingStep()
        XCTAssertEqual(session.frames, [start])

        try session.beginTransfer(by: 1, type: .handoff)
        try session.chooseTransferRecipient(3)
        try session.chooseTransferRecipient(2)
        try session.confirmPendingStep()
        try session.confirmPendingStep()
        XCTAssertEqual(session.frames, [start, Frame(players: start.players, owner: 2)])
        let decoded = try PlayJSON.decode(PlayJSON.encode(session.play))
        XCTAssertEqual(decoded.actions.count, 1)
        XCTAssertEqual(decoded.actions.first?.members.first?.type, .handoff)
        XCTAssertEqual(try decoded.frames(), session.frames)
    }

    func testGroupedHandoffChecksDistanceAtBothEnds() throws {
        let positions = try JSONDecoder().decode([Position].self, from: Data(
            "[[4,23],[6,23],[7,23],[5,23]]".utf8
        ))
        let passer = positions[0]
        let atLimit = positions[1]
        let outside = positions[2]
        let inside = positions[3]
        let handoff = Action(type: .handoff, player: 1, path: nil, to: 2)
        let cases = [(start: inside, end: atLimit, valid: true),
                     (start: atLimit, end: inside, valid: true),
                     (start: outside, end: inside, valid: false),
                     (start: inside, end: outside, valid: false)]

        for (start, end, valid) in cases {
            let frame = Frame(players: [1: passer, 2: start], owner: 1)
            let move = Action(type: .move, player: 2, path: [start, end], to: nil)
            for order in [[handoff, move], [move, handoff]] {
                if valid {
                    XCTAssertEqual(try frame.applying(order),
                                   Frame(players: [1: passer, 2: end], owner: 2))
                } else {
                    XCTAssertThrowsError(try frame.applying(order)) { error in
                        XCTAssertEqual(error as? PlayError, .invalid)
                    }
                }
            }
        }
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

    func testFiveParallelActionsThroughEditorPreserveOrderAndPassToMovingPlayer() throws {
        let sample = try BundledPlaySource.load()
        let order = [4, 2, 1, 3, 5]
        var expected: Frame?

        for players in [order, Array(order.reversed())] {
            var session = try makeSession(from: sample)
            let start = try XCTUnwrap(session.frames.last)
            let destination = try XCTUnwrap(Position(x: 6, y: 19))

            for player in players {
                if player == 1 {
                    try session.beginTransfer(by: player)
                    XCTAssertFalse(try XCTUnwrap(session.pendingStep).canAddParallel)
                    session.addParallelAction()
                    XCTAssertEqual(session.pendingStep?.current?.player, 1)
                    try session.chooseTransferRecipient(4)
                } else {
                    let position = try XCTUnwrap(start.players[player])
                    let end = try XCTUnwrap(Position(x: position.x, y: position.y + 1))
                    try session.draftMovement(by: player, along: [position, player == 4 ? destination : end])
                }

                if player != players.last {
                    XCTAssertTrue(try XCTUnwrap(session.pendingStep).canAddParallel)
                    session.addParallelAction()
                    XCTAssertFalse(session.canStartAction(by: player))
                    XCTAssertThrowsError(try session.confirmPendingStep())
                }
                XCTAssertTrue(session.play.actions.isEmpty)
                XCTAssertEqual(session.frames, [start])
            }

            let draft = try XCTUnwrap(session.pendingStep)
            XCTAssertEqual(draft.count, 5)
            XCTAssertFalse(draft.canAddParallel)
            session.addParallelAction()
            try session.confirmPendingStep()
            try session.confirmPendingStep()

            XCTAssertEqual(session.frames.count, 2)
            XCTAssertEqual(session.frames.last?.owner, 4)
            XCTAssertEqual(session.frames.last?.players[4], destination)
            XCTAssertNil(session.pendingStep)
            let decoded = try PlayJSON.decode(PlayJSON.encode(session.play))
            XCTAssertEqual(decoded.actions.count, 1)
            XCTAssertEqual(decoded.actions.first?.members.map(\.player), players)
            XCTAssertEqual(try decoded.frames(), session.frames)
            if let expected {
                XCTAssertEqual(session.frames.last, expected)
            } else {
                expected = session.frames.last
            }
        }
    }

    func testQueuedPlayerCannotActAgainAndCanBeRestoredBeforeCancelling() throws {
        let sample = try BundledPlaySource.load()
        var session = try makeSession(from: sample)
        let start = try XCTUnwrap(session.frames.last)
        let position = try XCTUnwrap(start.players[1])
        let end = try XCTUnwrap(Position(x: position.x + 1, y: position.y))
        try session.draftMovement(by: 1, along: [position, end])
        session.addParallelAction()

        XCTAssertThrowsError(try session.draftMovement(by: 1, along: [position, end]))
        XCTAssertThrowsError(try session.beginTransfer(by: 1))
        XCTAssertEqual(session.pendingStep?.queued.map(\.player), [1])
        XCTAssertNil(session.pendingStep?.current)
        session.returnToPreviousAction()
        XCTAssertEqual(session.pendingStep?.queued.count, 0)
        XCTAssertEqual(session.pendingStep?.current?.path, [position, end])

        session.addParallelAction()
        session.cancelPendingStep()
        XCTAssertNil(session.pendingStep)
        XCTAssertEqual(session.frames, [start])
        XCTAssertTrue(session.play.actions.isEmpty)
        XCTAssertTrue(session.canStartAction(by: 1))
    }

    func testGroupHandoffRejectsOutOfRangeEndpointAndKeepsTheDraft() throws {
        let sample = try BundledPlaySource.load()
        var session = try PlaySession.newBoard(court: sample.court)
        for (player, position) in sample.players {
            session.place(player, at: position)
        }
        let near = try XCTUnwrap(Position(x: 5, y: 23))
        let far = try XCTUnwrap(Position(x: 7, y: 23))
        session.place(2, at: near)
        session.assignBall(to: 1)
        try session.confirmSetup()
        let start = try XCTUnwrap(session.frames.last)

        try session.draftMovement(by: 2, along: [near, far])
        session.addParallelAction()
        XCTAssertThrowsError(try session.beginTransfer(by: 1, type: .handoff))
        XCTAssertEqual(session.pendingStep?.queued.first?.path, [near, far])
        session.cancelPendingStep()

        try session.beginTransfer(by: 1, type: .handoff)
        try session.chooseTransferRecipient(2)
        session.addParallelAction()
        XCTAssertThrowsError(try session.draftMovement(by: 2, along: [near, far]))
        XCTAssertEqual(session.pendingStep?.queued.first?.to, 2)
        XCTAssertNil(session.pendingStep?.current)
        XCTAssertTrue(session.play.actions.isEmpty)
        XCTAssertEqual(session.frames, [start])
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
        let orders = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
        for order in orders {
            let reorderedMembers = order.map { members[$0] }
            let actors = reorderedMembers.compactMap { $0["player"] as? Int }
            var reordered = json
            var reorderedSteps = steps
            reorderedSteps[0]["actions"] = reorderedMembers
            reordered["actions"] = reorderedSteps
            let reorderedPlay = try PlayJSON.decode(JSONSerialization.data(withJSONObject: reordered))
            XCTAssertEqual(reorderedPlay.actions[0].members.map(\.player), actors)
            XCTAssertEqual(try reorderedPlay.frames(), originalFrames, "Порядок участников: \(actors)")
        }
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

    func testRemovingLastGroupRestoresStartingFrame() throws {
        let demo = try BundledPlaySource.load()
        let group = try XCTUnwrap(demo.actions.first)
        var session = try PlaySession(play: demo.withActions([group]))
        let startingFrame = try XCTUnwrap(session.frames.first)

        XCTAssertEqual(group.members.count, 3)
        XCTAssertEqual(startingFrame.owner, 1)
        XCTAssertEqual(session.frames.last?.owner, 4)

        try session.removeLastStep(at: 1)

        XCTAssertTrue(session.play.actions.isEmpty)
        XCTAssertEqual(session.frames, [startingFrame])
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
