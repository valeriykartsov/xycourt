import SwiftUI
import UIKit

struct CourtGestureArea {
    let bounds: CGRect
    let players: [Int: CGPoint]
    var trayPlayers: [Int: CGPoint] = [:]
    var route: CourtRoute?

    func player(at point: CGPoint) -> Int? {
        nearestPlayer(at: point, in: players)
    }

    func trayPlayer(at point: CGPoint) -> Int? {
        nearestPlayer(at: point, in: trayPlayers)
    }

    private func nearestPlayer(at point: CGPoint, in players: [Int: CGPoint]) -> Int? {
        let halfSize = BoardStyle.touchSize / 2
        return players.compactMap { id, center -> (id: Int, distance: CGFloat)? in
            let dx = abs(center.x - point.x)
            let dy = abs(center.y - point.y)
            guard dx <= halfSize, dy <= halfSize else { return nil }
            return (id, dx * dx + dy * dy)
        }.min { ($0.distance, $0.id) < ($1.distance, $1.id) }?.id
    }

    func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX),
                y: min(max(point.y, bounds.minY), bounds.maxY))
    }

    func position(at point: CGPoint) -> Position? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        return Position(x: (point.x - bounds.minX) / bounds.width * 15,
                        y: (point.y - bounds.minY) / bounds.height * 28)
    }
}

struct CourtRoute {
    enum Target: Equatable {
        case endpoint
        case bend(Int)
    }

    private let points: [CGPoint]
    private let curve: [CGPoint]
    private let samples: [CGPoint]

    init(points: [CGPoint]) {
        self.points = points
        curve = Self.smoothed(points)
        guard let first = points.first, let last = points.last else {
            samples = []
            return
        }
        let segments = zip(curve, curve.dropFirst()).map { ($0, $1, hypot($1.x - $0.x, $1.y - $0.y)) }
        let length = segments.reduce(0) { $0 + $1.2 }
        guard length > 0 else {
            samples = []
            return
        }
        var result = [first]
        var distance: CGFloat = 0
        for (from, to, segmentLength) in segments where segmentLength > 0 {
            while result.count < 24 {
                let next = length * CGFloat(result.count) / 24
                guard next <= distance + segmentLength else { break }
                result.append(Self.mix(from, to, (next - distance) / segmentLength))
            }
            distance += segmentLength
        }
        result.append(last)
        samples = result
    }

    func target(at location: CGPoint) -> Target? {
        guard let end = points.last else { return nil }
        let dx = abs(location.x - end.x)
        let dy = abs(location.y - end.y)
        let isOnMarker = max(dx, dy) <= BoardStyle.playerSize / 2
        let isNearMarker = max(dx, dy) <= BoardStyle.touchSize / 2
        if isOnMarker { return .endpoint }

        let hitsLine = zip(curve, curve.dropFirst()).contains { from, to in
            let dx = to.x - from.x
            let dy = to.y - from.y
            let lengthSquared = dx * dx + dy * dy
            guard lengthSquared > 0 else { return false }
            let projection = ((location.x - from.x) * dx + (location.y - from.y) * dy) / lengthSquared
            let point = Self.mix(from, to, min(1, max(0, projection)))
            return hypot(point.x - location.x, point.y - location.y) <= 11
        }
        if hitsLine, let nearest = samples.indices.dropFirst().dropLast().min(by: {
            hypot(samples[$0].x - location.x, samples[$0].y - location.y)
                < hypot(samples[$1].x - location.x, samples[$1].y - location.y)
        }) {
            return .bend(nearest)
        }
        return isNearMarker ? .endpoint : nil
    }

    func dragging(_ target: Target, from origin: CGPoint, to location: CGPoint) -> [CGPoint] {
        let dx = location.x - origin.x
        let dy = location.y - origin.y
        if dx == 0 && dy == 0 { return points }
        func shifted(_ point: CGPoint, weight: CGFloat) -> CGPoint {
            CGPoint(x: point.x + dx * weight, y: point.y + dy * weight)
        }
        switch target {
        case .endpoint:
            guard let end = points.last else { return points }
            return Array(points.dropLast()) + [shifted(end, weight: 1)]
        case let .bend(peak):
            let last = samples.count - 1
            guard peak > 0, peak < last else { return points }
            return samples.enumerated().map { index, point in
                let weight = index <= peak ? CGFloat(index) / CGFloat(peak)
                    : CGFloat(last - index) / CGFloat(last - peak)
                return shifted(point, weight: weight)
            }
        }
    }

    static func smoothed(_ points: [CGPoint]) -> [CGPoint] {
        guard let start = points.first, let end = points.last else { return [] }
        var result = [start]
        var previous = start
        for (control, next) in zip(points.dropFirst(), points.dropFirst(2)) {
            let midpoint = mix(control, next, 0.5)
            for step in 1...4 {
                let t = CGFloat(step) / 4
                result.append(mix(mix(previous, control, t), mix(control, midpoint, t), t))
            }
            previous = midpoint
        }
        result.append(end)
        return result
    }

    private static func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}

struct CourtGesture {
    static let holdDuration: TimeInterval = 0.46
    private static let dragDistance: CGFloat = 6

    enum Event: Equatable {
        case tap(Int?)
        case courtTap(CGPoint)
        case hold(Int)
        case drag(Int, CGPoint)
        case drop(Int, CGPoint)
        case editRoute(CourtRoute.Target, from: CGPoint, to: CGPoint, finished: Bool)
        case clearDrag
    }

    private enum Phase {
        case idle
        case pressed(Int?, origin: CGPoint, canHold: Bool)
        case dragging(Int)
        case editingRoute(CourtRoute.Target, origin: CGPoint, dragging: Bool)
        case held
    }

    private var phase = Phase.idle

    var isWaitingForHold: Bool {
        if case .pressed(.some, _, true) = phase { return true }
        return false
    }

    mutating func begin(at point: CGPoint, in area: CourtGestureArea, contacts: Int) -> Event? {
        guard contacts == 1 else { return cancel() }
        if let route = area.route {
            if let target = route.target(at: point) {
                phase = .editingRoute(target, origin: point, dragging: false)
            }
            return nil
        }
        let trayPlayer = area.trayPlayer(at: point)
        let player = trayPlayer ?? area.player(at: point)
        if player != nil || area.bounds.contains(point) {
            phase = .pressed(player, origin: point, canHold: trayPlayer == nil)
        }
        return nil
    }

    mutating func move(to point: CGPoint) -> Event? {
        switch phase {
        case let .pressed(player, origin, _) where movedFarEnough(from: origin, to: point):
            guard let player else {
                phase = .idle
                return nil
            }
            phase = .dragging(player)
            return .drag(player, point)
        case let .dragging(player):
            return .drag(player, point)
        case let .editingRoute(target, origin, dragging) where dragging || movedFarEnough(from: origin, to: point):
            phase = .editingRoute(target, origin: origin, dragging: true)
            return .editRoute(target, from: origin, to: point, finished: false)
        default:
            return nil
        }
    }

    mutating func hold() -> Event? {
        guard case let .pressed(player?, _, true) = phase else { return nil }
        phase = .held
        return .hold(player)
    }

    mutating func end(at point: CGPoint, placingPlayers: Bool = false) -> Event? {
        if case let .pressed(player, origin, _) = phase {
            phase = .idle
            if !movedFarEnough(from: origin, to: point) {
                return placingPlayers && player == nil ? .courtTap(point) : .tap(player)
            }
            if let player { return .drop(player, point) }
        }
        if case let .dragging(player) = phase {
            phase = .idle
            return .drop(player, point)
        }
        if case let .editingRoute(target, origin, dragging) = phase,
           dragging || movedFarEnough(from: origin, to: point) {
            phase = .idle
            return .editRoute(target, from: origin, to: point, finished: true)
        }
        return cancel()
    }

    mutating func cancel() -> Event? {
        defer { phase = .idle }
        if case .dragging = phase { return .clearDrag }
        if case .editingRoute(_, _, true) = phase { return .clearDrag }
        return nil
    }

    private func movedFarEnough(from origin: CGPoint, to point: CGPoint) -> Bool {
        hypot(point.x - origin.x, point.y - origin.y) >= Self.dragDistance
    }
}

struct CourtTouchSurface: UIViewRepresentable {
    let area: CourtGestureArea
    var placingPlayers = false
    let onEvent: (CourtGesture.Event) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.isMultipleTouchEnabled = true
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.area = area
        view.placingPlayers = placingPlayers
        view.onEvent = onEvent
    }

    final class TouchView: UIView {
        var area: CourtGestureArea?
        var placingPlayers = false
        var onEvent: ((CourtGesture.Event) -> Void)?

        private var gesture = CourtGesture()
        private var holdTimer: Timer?
        private var contacts = Set<UITouch>()
        private var primary: UITouch?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window == nil else { return }
            holdTimer?.invalidate()
            holdTimer = nil
            primary = nil
            contacts.removeAll()
            _ = gesture.cancel()
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            contacts.formUnion(touches)
            guard let area, let touch = touches.first else { return }
            primary = contacts.count == 1 ? touch : nil
            deliver(gesture.begin(at: touch.location(in: self), in: area, contacts: contacts.count))
            if gesture.isWaitingForHold {
                let timer = Timer(timeInterval: CourtGesture.holdDuration, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { self?.recognizeHold() }
                }
                holdTimer = timer
                RunLoop.main.add(timer, forMode: .common)
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let primary, touches.contains(primary) else { return }
            deliver(gesture.move(to: primary.location(in: self)))
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            contacts.subtract(touches)
            guard let primary, touches.contains(primary) else { return }
            self.primary = nil
            deliver(gesture.end(at: primary.location(in: self), placingPlayers: placingPlayers))
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            contacts.subtract(touches)
            primary = nil
            deliver(gesture.cancel())
        }

        private func recognizeHold() {
            deliver(gesture.hold())
        }

        private func deliver(_ event: CourtGesture.Event?) {
            if !gesture.isWaitingForHold {
                holdTimer?.invalidate()
                holdTimer = nil
            }
            if let event { onEvent?(event) }
        }
    }
}
