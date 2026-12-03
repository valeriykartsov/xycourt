struct PendingStep {
    let queued: [Action]
    let current: Action?
}

enum PlaySessionError: Error {
    case setupRequired
    case incompleteStep
}

struct PlaySession {
    private(set) var play: Play
    private(set) var frames: [Frame]
    var pendingStep: PendingStep?

    init(play: Play) throws {
        self.play = play
        frames = try play.frames()
    }

    mutating func cancelPendingStep() {
        pendingStep = nil
    }

    mutating func confirmPendingStep() throws {
        guard let pendingStep else { return }
        guard play.confirmed, let lastFrame = frames.last else {
            throw PlaySessionError.setupRequired
        }
        guard let current = pendingStep.current else {
            throw PlaySessionError.incompleteStep
        }

        let step = try Step(members: pendingStep.queued + [current])
        let nextFrame = try lastFrame.applying(step.members)
        play = play.appending(step)
        frames.append(nextFrame)
        self.pendingStep = nil
    }

    mutating func saveAndExit(persist: (Play) throws -> Void) throws {
        // Keep the live draft until the confirmed candidate has been written.
        var candidate = self
        try candidate.confirmPendingStep()
        try persist(candidate.play)
        self = candidate
    }
}
