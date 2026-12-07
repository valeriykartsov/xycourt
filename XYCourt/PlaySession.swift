struct PendingStep {
    let queued: [Action]
    let current: Action?
    let replacementIndex: Int?

    init(queued: [Action], current: Action?, replacementIndex: Int? = nil) {
        self.queued = queued
        self.current = current
        self.replacementIndex = replacementIndex
    }

    var queuedPlayers: Set<Int> { Set(queued.map(\.player)) }
    var count: Int { queued.count + (current == nil ? 0 : 1) }
    var canConfirm: Bool { current.map { !$0.isTransfer || $0.to != nil } ?? false }
    var canAddParallel: Bool {
        replacementIndex == nil && canConfirm && count < SetupDraft.playerNumbers.count
    }

    func members(with action: Action) -> [Action] {
        guard let replacementIndex else { return queued + [action] }
        var members = queued
        members.insert(action, at: replacementIndex)
        return members
    }
}

struct SetupDraft {
    static let playerNumbers = 1...5

    private(set) var frame = Frame(players: [:], owner: nil)

    var canConfirm: Bool {
        frame.players.count == Self.playerNumbers.count && frame.owner != nil
    }

    mutating func place(_ player: Int, at position: Position) {
        guard Self.playerNumbers.contains(player) else { return }
        frame.players[player] = position
    }

    mutating func assignBall(to player: Int) {
        guard frame.players[player] != nil else { return }
        frame.owner = player
    }
}

enum PlaySessionError: Error {
    case setupRequired
    case incompleteSetup
    case incompleteStep
}

struct PlaySession {
    private(set) var play: Play
    private(set) var frames: [Frame]
    private(set) var setupDraft: SetupDraft?
    var pendingStep: PendingStep?

    var pendingInputFrame: Frame? {
        pendingStep?.replacementIndex == nil ? frames.last : frames.dropLast().last
    }

    init(play: Play) throws {
        self.play = play
        frames = try play.frames()
        setupDraft = play.confirmed ? nil : SetupDraft()
    }

    static func newBoard(court: Play.Court) throws -> PlaySession {
        try PlaySession(play: Play(schemaVersion: Play.currentSchemaVersion, court: court,
                                   name: "Новая комбинация", players: [:], owner: nil,
                                   confirmed: false, actions: []))
    }

    mutating func place(_ player: Int, at position: Position) {
        setupDraft?.place(player, at: position)
    }

    mutating func assignBall(to player: Int) {
        setupDraft?.assignBall(to: player)
    }

    mutating func confirmSetup() throws {
        guard let setupDraft, setupDraft.canConfirm else { throw PlaySessionError.incompleteSetup }
        let candidate = Play(schemaVersion: play.schemaVersion, court: play.court, name: play.name,
                             players: setupDraft.frame.players, owner: setupDraft.frame.owner,
                             confirmed: true, actions: [])
        let candidateFrames = try candidate.frames()
        play = candidate
        frames = candidateFrames
        self.setupDraft = nil
    }

    mutating func cancelPendingStep() {
        pendingStep = nil
    }

    func canChangeLastStep(at frameIndex: Int) -> Bool {
        pendingStep == nil && frameIndex > 0 && frameIndex == frames.count - 1
    }

    mutating func beginLastStepEdit(at frameIndex: Int, player: Int) throws {
        guard canChangeLastStep(at: frameIndex), let lastStep = play.actions.last,
              let memberIndex = lastStep.members.firstIndex(where: { $0.player == player })
        else { throw PlayError.invalid }

        var queued = lastStep.members
        let current = queued.remove(at: memberIndex)
        pendingStep = PendingStep(queued: queued, current: current, replacementIndex: memberIndex)
    }

    mutating func removeLastStep(at frameIndex: Int) throws {
        guard canChangeLastStep(at: frameIndex) else { throw PlayError.invalid }
        play = play.withActions(Array(play.actions.dropLast()))
        frames.removeLast()
    }

    mutating func addParallelAction() {
        guard let pendingStep, pendingStep.canAddParallel, let current = pendingStep.current else { return }
        self.pendingStep = PendingStep(queued: pendingStep.queued + [current], current: nil)
    }

    mutating func returnToPreviousAction() {
        guard let pendingStep, pendingStep.current == nil, let previous = pendingStep.queued.last else { return }
        self.pendingStep = PendingStep(queued: Array(pendingStep.queued.dropLast()), current: previous)
    }

    func canStartAction(by player: Int) -> Bool {
        pendingStep?.current == nil && pendingStep?.queuedPlayers.contains(player) != true
    }

    mutating func beginTransfer(by player: Int, type: Action.Kind = .pass) throws {
        guard play.confirmed, let frame = frames.last else { throw PlaySessionError.setupRequired }
        let action = Action(type: type, player: player, path: nil, to: nil)
        let queued = pendingStep?.queued ?? []
        guard canStartAction(by: player), !frame.recipients(for: action, alongside: queued).isEmpty else {
            throw PlayError.invalid
        }
        pendingStep = PendingStep(queued: queued, current: action)
    }

    mutating func chooseTransferRecipient(_ player: Int) throws {
        guard let pendingStep, let current = pendingStep.current, current.isTransfer else {
            throw PlayError.invalid
        }
        let action = Action(type: current.type, player: current.player, path: nil, to: player)
        try updateValidatedDraft(action, queued: pendingStep.queued, replacementIndex: pendingStep.replacementIndex)
    }

    mutating func draftMovement(by player: Int, along path: [Position]) throws {
        guard play.confirmed, let frame = frames.last else { throw PlaySessionError.setupRequired }
        guard canStartAction(by: player) else { throw PlayError.invalid }

        let action = Action(type: frame.owner == player ? .dribble : .move,
                            player: player, path: path, to: nil)
        try updateMovementDraft(action, queued: pendingStep?.queued ?? [])
    }

    mutating func reviseMovement(path: [Position]? = nil, type: Action.Kind? = nil) throws {
        guard let pendingStep, let current = pendingStep.current, current.isMovement else {
            throw PlayError.invalid
        }
        let revised = Action(type: type ?? current.type, player: current.player,
                             path: path ?? current.path, to: nil)
        try updateMovementDraft(revised, queued: pendingStep.queued, replacementIndex: pendingStep.replacementIndex)
    }

    private mutating func updateMovementDraft(_ action: Action, queued: [Action], replacementIndex: Int? = nil) throws {
        guard action.isMovement, let path = action.path, let end = path.last,
              path.dropLast().contains(where: { $0 != end }) else { throw PlayError.invalid }
        try updateValidatedDraft(action, queued: queued, replacementIndex: replacementIndex)
    }

    private mutating func updateValidatedDraft(_ action: Action, queued: [Action], replacementIndex: Int?) throws {
        guard play.confirmed, let frame = pendingInputFrame else { throw PlaySessionError.setupRequired }
        let draft = PendingStep(queued: queued, current: action, replacementIndex: replacementIndex)
        let step = try Step(members: draft.members(with: action))
        _ = try frame.applying(step.members)
        pendingStep = draft
    }

    mutating func confirmPendingStep() throws {
        guard let pendingStep else { return }
        guard play.confirmed, let inputFrame = pendingInputFrame else {
            throw PlaySessionError.setupRequired
        }
        guard pendingStep.canConfirm, let current = pendingStep.current else {
            throw PlaySessionError.incompleteStep
        }

        let step = try Step(members: pendingStep.members(with: current))
        let nextFrame = try inputFrame.applying(step.members)
        if pendingStep.replacementIndex != nil {
            play = play.withActions(play.actions.dropLast() + [step])
            frames[frames.count - 1] = nextFrame
        } else {
            play = play.appending(step)
            frames.append(nextFrame)
        }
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
