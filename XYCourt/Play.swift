import Foundation

struct Position: Decodable, Equatable {
    let x: Double
    let y: Double

    init(from decoder: Decoder) throws {
        var values = try decoder.unkeyedContainer()
        x = try values.decode(Double.self)
        y = try values.decode(Double.self)
        guard values.isAtEnd, (0...15).contains(x), (0...28).contains(y) else {
            throw PlayError.invalid
        }
    }
}

enum PlayError: Error { case invalid }

struct Action: Decodable {
    enum Kind: String, Decodable { case pass, handoff, move, dribble, screen }
    let type: Kind
    let player: Int
    let path: [Position]?
    let to: Int?
}

struct Step: Decodable {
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
}

struct Frame: Equatable {
    var players: [Int: Position]
    var owner: Int?

    // Read preconditions from self. Commit all endpoints together.
    func applying(_ actions: [Action], handoffRadius: Double = 2) throws -> Frame {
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
                  hypot(from.x - before.x, from.y - before.y) <= handoffRadius,
                  hypot(from.x - after.x, from.y - after.y) <= handoffRadius
            else { throw PlayError.invalid }
        }
        return next
    }
}

struct Play: Decodable {
    struct Court: Decodable {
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
        guard schemaVersion == 3, court.width == 15, court.length == 28,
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
        Play(schemaVersion: schemaVersion, court: court, name: name, players: players,
             owner: owner, confirmed: confirmed, actions: actions + [step])
    }
}
