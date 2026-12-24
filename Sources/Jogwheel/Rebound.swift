import Observation
import SwiftUI

/// A wall of bricks, a ball, and a paddle that follows the wheel.
@Observable final class Rebound {
    enum State { case ready, playing, paused, over }
    struct Brick: Hashable { var row: Int, column: Int }

    /// The whole screen below the title. On another player's screen the wall is built again.
    var size = CGSize(width: ScreenLayout.classic.size.width, height: ScreenLayout.classic.height) {
        didSet { if size != oldValue { (paddle, wanted) = (middle, middle); build() } }
    }
    static let rows = 5, columns = 9, wall = 22.0, radius = 3.0, paddleSize = CGSize(width: 40, height: 5)
    private static let reach = Double(paddleSize.width) / 2
    var brickSize: CGSize { CGSize(width: size.width / CGFloat(Self.columns), height: 9) }
    var paddleY: Double { size.height - 12 }
    private var middle: Double { size.width / 2 }
    /// How far one step of the wheel moves the paddle. A full turn crosses the screen.
    static let stride = 9.0

    private(set) var state = State.ready
    private(set) var bricks: Set<Brick> = []
    private(set) var ball = CGPoint.zero
    private(set) var way = CGVector.zero
    /// The paddle's middle, and where the wheel wants it.
    private(set) var paddle: Double = ScreenLayout.classic.size.width / 2
    private var wanted: Double = ScreenLayout.classic.size.width / 2
    private(set) var lives = 3
    private(set) var level = 1
    private(set) var score = 0
    private(set) var best = UserDefaults.standard.integer(forKey: "reboundBest")

    init() { build() }

    private func build() {
        bricks = Set((0..<Self.rows).flatMap { row in (0..<Self.columns).map { Brick(row: row, column: $0) } })
        rest()
    }
    /// Puts the ball on the paddle.
    private func rest() { state = .ready; ball = CGPoint(x: paddle, y: paddleY - Self.radius) }

    var speed: Double { min(240, 115 + Double(level) * 15 + Double(Self.rows * Self.columns - bricks.count)) }

    func press() {
        switch state {
        case .ready:
            // Up, and a little to the side with more room.
            aim(paddle < middle ? 0.35 : -0.35)
            state = .playing
        case .playing: state = .paused
        case .paused: state = .playing
        case .over:
            (lives, level, score) = (3, 1, 0)
            build()
        }
    }
    func pause() { if state == .playing { state = .paused } }

    func turn(_ steps: Int) {
        guard state != .over, state != .paused else { return }
        wanted = max(Self.reach, min(size.width - Self.reach, wanted + Double(steps) * Self.stride))
        // Without a running clock nothing glides.
        if state == .ready { paddle = wanted; rest() }
    }

    /// Sends the ball up, at an angle from straight up, in radians.
    private func aim(_ angle: Double) { way = CGVector(dx: sin(angle), dy: -cos(angle)) }

    /// Moves everything on. In steps shorter than the ball, so that it can't jump through a brick.
    func step(_ seconds: Double) {
        var left = min(seconds, 0.05)
        while left > 0, state == .playing {
            let slice = min(left, 0.008)
            left -= slice
            let glide = 900 * slice
            paddle += max(-glide, min(glide, wanted - paddle))
            move(speed * slice)
        }
    }

    private func move(_ distance: Double) {
        let before = ball
        ball.x += way.dx * distance
        ball.y += way.dy * distance
        if ball.x < Self.radius { ball.x = Self.radius; way.dx = abs(way.dx) }
        if ball.x > size.width - Self.radius { ball.x = size.width - Self.radius; way.dx = -abs(way.dx) }
        if ball.y < Self.radius { ball.y = Self.radius; way.dy = abs(way.dy) }
        hitBrick(from: before)

        let offset = (ball.x - paddle) / (Self.reach + Self.radius)
        if way.dy > 0, before.y + Self.radius <= paddleY + 1, ball.y + Self.radius >= paddleY, abs(offset) <= 1 {
            // The further out it lands, the flatter it leaves. That is how to steer.
            ball.y = paddleY - Self.radius
            aim(offset * 1.05)
        }
        if ball.y > size.height + 10 {
            lives -= 1
            if lives > 0 { rest() } else {
                state = .over
                if score > best { best = score; UserDefaults.standard.set(best, forKey: "reboundBest") }
            }
        }
    }

    func box(of brick: Brick) -> CGRect {
        CGRect(x: Double(brick.column) * brickSize.width, y: Self.wall + Double(brick.row) * brickSize.height, width: brickSize.width, height: brickSize.height).insetBy(dx: 0.75, dy: 0.75)
    }

    /// One brick at a time, the nearest.
    private func hitBrick(from before: CGPoint) {
        let touched = bricks.filter { box(of: $0).insetBy(dx: -Self.radius, dy: -Self.radius).contains(ball) }
        guard let brick = touched.min(by: { hypot(box(of: $0).midX - ball.x, box(of: $0).midY - ball.y) < hypot(box(of: $1).midX - ball.x, box(of: $1).midY - ball.y) }) else { return }
        bricks.remove(brick)
        score += (Self.rows - brick.row) * 10
        let frame = self.box(of: brick)
        // It came from the side only if it wasn't above or below the brick a moment ago.
        if before.x > frame.minX - Self.radius, before.x < frame.maxX + Self.radius { way.dy = before.y < frame.midY ? -abs(way.dy) : abs(way.dy) }
        else { way.dx = before.x < frame.midX ? -abs(way.dx) : abs(way.dx) }
        if bricks.isEmpty { level += 1; build() }
    }
}

struct ReboundView: View {
    let model: PlayerModel

    var body: some View {
        let game = model.extras.games.rebound
        TimelineView(.animation(paused: game.state != .playing)) { time in
            Canvas { drawing, size in draw(game, in: &drawing, size) }
                .onChange(of: time.date) { old, new in game.step(new.timeIntervalSince(old)) }
        }
        .background(LinearGradient(colors: ScreenColor.night, startPoint: .top, endPoint: .bottom))
        .overlay {
            switch game.state {
            case .over: GameMessage(model: model, title: "Game over", text: "Score \(game.score), best \(game.best)")
            case .paused: GameMessage(model: model, title: "Paused", text: "Press the centre button to go on.")
            case .ready where game.level == 1 && game.lives == 3: GameMessage(model: model, title: "Rebound", text: "The wheel moves the paddle. The centre button starts.").allowsHitTesting(false)
            case .ready, .playing: EmptyView()
            }
        }
        // The ball doesn't wait for someone who is elsewhere.
        .onDisappear { game.pause() }
        .onChange(of: model.isLocked || model.extras.isCovering || model.backlight.isOff) { game.pause() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rebound. Score \(game.score), \(game.lives) lives, level \(game.level).")
    }

    private func draw(_ game: Rebound, in drawing: inout GraphicsContext, _ size: CGSize) {
        func paint(_ path: Path, _ colors: [Color], _ box: CGRect) {
            drawing.fill(path, with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 0, y: box.minY), endPoint: CGPoint(x: 0, y: box.maxY)))
        }
        drawing.draw(model.label("\(game.score)", 11).foregroundStyle(.white), at: CGPoint(x: 6, y: 10), anchor: .leading)
        drawing.draw(model.label("Level \(game.level)", 11).foregroundStyle(.white.opacity(0.7)), at: CGPoint(x: size.width / 2, y: 10))
        for life in 0..<max(0, game.lives) { drawing.fill(Path(ellipseIn: CGRect(x: size.width - 11 - Double(life) * 9, y: 7, width: 6, height: 6)), with: .color(.white)) }
        for brick in game.bricks {
            let box = game.box(of: brick)
            paint(Path(roundedRect: box, cornerRadius: 1.5), ScreenColor.bricks[brick.row], box)
        }
        let paddle = CGRect(x: game.paddle - Rebound.paddleSize.width / 2, y: game.paddleY, width: Rebound.paddleSize.width, height: Rebound.paddleSize.height)
        paint(Path(roundedRect: paddle, cornerRadius: 2.5), [Color(white: 0.98), Color(white: 0.6)], paddle)
        drawing.fill(Path(ellipseIn: CGRect(x: game.ball.x - Rebound.radius, y: game.ball.y - Rebound.radius, width: Rebound.radius * 2, height: Rebound.radius * 2)), with: .color(.white))
    }
}
