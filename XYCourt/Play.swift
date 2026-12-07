import Foundation

struct Position: Codable, Equatable {
    let x: Double
    let y: Double

    init?(x: Double, y: Double) {
        guard (0...15).contains(x), (0...28).contains(y) else { return nil }
        self.x = x
        self.y = y
    }

    init(from decoder: Decoder) throws {
        var values = try decoder.unkeyedContainer()
        let x = try values.decode(Double.self)
        let y = try values.decode(Double.self)
        guard values.isAtEnd, let position = Position(x: x, y: y) else { throw PlayError.invalid }
        self = position
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.unkeyedContainer()
        try values.encode(x)
        try values.encode(y)
    }
}

enum PlayError: Error, Equatable {
    case invalid
    case unsupportedSchemaVersion(Int)
}

struct Action: Codable {
    enum Kind: String, Codable { case pass, handoff, move, dribble, screen }
    let type: Kind
    let player: Int
    let path: [Position]?
    let to: Int?

    var isTransfer: Bool { type == .pass || type == .handoff }

    var isMovement: Bool {
        type == .move || type == .screen || type == .dribble
    }
}

struct Step: Codable {
    let members: [Action]

    private enum Keys: String, CodingKey { case type, actions }

    init(members: [Action]) throws {
        guard (1...5).contains(members.count) else { throw PlayError.invalid }
        self.members = members
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        if try values.decode(String.self, forKey: .type) == "group" {
            members = try values.decode([Action].self, forKey: .actions)
            guard (2...5).contains(members.count) else { throw PlayError.invalid }
        } else {
            members = [try Action(from: decoder)]
        }
    }

    func encode(to encoder: Encoder) throws {
        if members.count == 1, let action = members.first {
            try action.encode(to: encoder)
        } else {
            var values = encoder.container(keyedBy: Keys.self)
            try values.encode("group", forKey: .type)
            try values.encode(members, forKey: .actions)
        }
    }
}

struct Frame: Equatable {
    var players: [Int: Position]
    var owner: Int?

    static let handoffRadius: Double = 2

    func recipients(for action: Action, alongside queued: [Action] = []) -> Set<Int> {
        guard action.isTransfer, owner == action.player, let sender = players[action.player] else { return [] }
        return Set(players.compactMap { id, position in
            guard id != action.player else { return nil }
            if action.type == .handoff {
                let end = queued.first { $0.player == id }?.path?.last ?? position
                guard Self.isWithinHandoffRange(sender, position, radius: Self.handoffRadius),
                      Self.isWithinHandoffRange(sender, end, radius: Self.handoffRadius) else { return nil }
            }
            return id
        })
    }

    private static func isWithinHandoffRange(_ sender: Position, _ receiver: Position, radius: Double) -> Bool {
        hypot(sender.x - receiver.x, sender.y - receiver.y) <= radius
    }

    // Read preconditions from self. Commit all endpoints together.
    func applying(_ actions: [Action], handoffRadius: Double = Frame.handoffRadius) throws -> Frame {
        var next = self
        var actors = Set<Int>()
        for action in actions {
            let actor = action.player
            guard actors.insert(actor).inserted, let start = players[actor] else {
                throw PlayError.invalid
            }
            switch action.type {
            case .pass, .handoff:
                guard actor == owner, action.path == nil,
                      let receiver = action.to, receiver != actor, players[receiver] != nil
                else { throw PlayError.invalid }
                next.owner = receiver
            case .move, .screen, .dribble:
                guard (actor == owner) == (action.type == .dribble),
                      action.to == nil, let path = action.path, path.count >= 2,
                      path.first == start, let end = path.last else { throw PlayError.invalid }
                next.players[actor] = end
            }
        }
        for action in actions where action.type == .handoff {
            guard let from = players[action.player], let receiver = action.to,
                  let before = players[receiver], let after = next.players[receiver],
                  Self.isWithinHandoffRange(from, before, radius: handoffRadius),
                  Self.isWithinHandoffRange(from, after, radius: handoffRadius)
            else { throw PlayError.invalid }
        }
        return next
    }
}

struct Play: Codable {
    static let currentSchemaVersion = 3

    struct Court: Codable {
        let width: Int
        let length: Int
        let units: String
        let origin: String
    }
    let schemaVersion: Int
    let court: Court
    let name: String
    let players: [Int: Position]
    let owner: Int?
    let confirmed: Bool
    let actions: [Step]

    func frames() throws -> [Frame] {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw PlayError.unsupportedSchemaVersion(schemaVersion)
        }
        guard court.width == 15, court.length == 28,
              court.units == "m", court.origin == "top-left" else { throw PlayError.invalid }
        if confirmed {
            guard Set(players.keys) == Set(1...5), let owner, players[owner] != nil
            else { throw PlayError.invalid }
        } else {
            guard players.isEmpty, owner == nil, actions.isEmpty else { throw PlayError.invalid }
        }
        var current = Frame(players: players, owner: owner)
        var result = [current]
        for step in actions {
            current = try current.applying(step.members)
            result.append(current)
        }
        return result
    }

    func appending(_ step: Step) -> Play {
        withActions(actions + [step])
    }

    func withActions(_ actions: [Step]) -> Play {
        Play(schemaVersion: schemaVersion, court: court, name: name, players: players,
             owner: owner, confirmed: confirmed, actions: actions)
    }
}

extension Play {
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, court, name, players, owner, confirmed, actions
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try values.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == Self.currentSchemaVersion else {
            throw PlayError.unsupportedSchemaVersion(schemaVersion)
        }
        court = try values.decode(Court.self, forKey: .court)
        name = try values.decode(String.self, forKey: .name)
        let positions = try values.decode([String: Position].self, forKey: .players)
        var startingPlayers: [Int: Position] = [:]
        for (key, position) in positions {
            guard let number = Int(key), (1...5).contains(number), String(number) == key else {
                throw PlayError.invalid
            }
            startingPlayers[number] = position
        }
        players = startingPlayers
        owner = try values.decodeIfPresent(Int.self, forKey: .owner)
        confirmed = try values.decode(Bool.self, forKey: .confirmed)
        actions = try values.decode([Step].self, forKey: .actions)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(schemaVersion, forKey: .schemaVersion)
        try values.encode(court, forKey: .court)
        try values.encode(name, forKey: .name)
        let positions = Dictionary(uniqueKeysWithValues: players.map { (String($0.key), $0.value) })
        try values.encode(positions, forKey: .players)
        try values.encode(owner, forKey: .owner)
        try values.encode(confirmed, forKey: .confirmed)
        try values.encode(actions, forKey: .actions)
    }
}

enum PlayJSON {
    static func decode(_ data: Data) throws -> Play {
        let play = try JSONDecoder().decode(Play.self, from: data)
        _ = try play.frames()
        return play
    }

    static func encode(_ play: Play) throws -> Data {
        _ = try play.frames()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(play)
    }
}
