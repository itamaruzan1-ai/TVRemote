import Foundation

/// Small real physics for the popcorn: kernels fall, bump into each other, roll and come to rest.
/// Most fly in front of nothing and behind the poster, down to the heap. A few are in the poster's own
/// plane: they hit its top edge, bounce, and go on over the side.
final class PopcornWorld {
    struct Kernel {
        var x, y, px, py, vx, vy: Double
        let radius, scale: Double
        var angle, spin: Double
        let kind: Int
        let front: Bool             // in the poster's plane
        var solid = false           // came out from behind the poster and now collides with it
        var asleep = false
        var still = 0.0
        var out = false             // left the pot, which is a solid thing for it from now on
        var eaten = false           // fell back into the pot
        var leap: Double?           // when it is thrown up again

        mutating func wake() { asleep = false; still = 0 }
    }

    private(set) var kernels: [Kernel] = []
    /// Since the last look: how many popped, and how many landed on the poster.
    private(set) var popped = 0
    private(set) var landed = 0
    var popping = true
    var posterThere = true
    /// Only getting warm: now and then one jumps out over the edge of the pot and stays on the floor.
    var simmering = false
    /// The rectangle is a pot, not a poster: they come out of its mouth, and nothing passes behind it.
    var pot = false
    var potLeft = 0.5               // how far its left side is from the middle, of its whole width
    var zoom = 1.0                  // larger kernels on a larger screen

    private var width = 0.0, height = 0.0
    private var left = 0.0, right = 0.0, top = 0.0, bottom = 0.0
    private var clock = 0.0, nextBurst = 0.35
    private var last: Date?
    private var side: Double { Self.cell * max(1, zoom) }
    private var surge = 0               // quick bursts at once, when it boils over
    private let most = 470              // enough to reach well behind the poster

    /// The mouth takes what falls into it; the edge, the handles and the sides throw off what comes from outside.
    private func potWalls(_ k: UnsafeMutableBufferPointer<Kernel>) {
        let middle = (left + right) / 2, wide = right - left, rim = top + (bottom - top) * 0.085
        for i in 0..<k.count where !k[i].asleep && !k[i].eaten {
            let r = k[i].radius, dx = k[i].x - middle
            if !k[i].out {
                guard k[i].vy > 0, k[i].y > rim - r * 0.3, k[i].py <= k[i].y else { continue }
                if abs(dx) < wide * 0.33 { if k[i].y > rim + r { k[i].eaten = true }; continue }
                k[i].out = true
            }
            let half = wide * (dx < 0 ? potLeft : 0.5) + r * 0.8, up = rim - r * 0.5, down = bottom + r * 0.8
            guard abs(dx) < half, k[i].y > up, k[i].y < down else { continue }
            let toSide = half - abs(dx), toTop = k[i].y - up, toFloor = down - k[i].y, way: Double = dx < 0 ? -1 : 1
            if toTop < toSide && toTop < toFloor {
                k[i].y = up
                if k[i].vy > 0 { k[i].vy *= -0.35 }
                k[i].vx = way * max(130, abs(k[i].vx))          // off the edge, and away
            } else if toFloor < toSide {
                k[i].y = down
                if k[i].vy < 0 { k[i].vy *= -0.2 }
            } else {
                k[i].x = middle + way * half
                if k[i].vx * way < 0 { k[i].vx *= -0.3 }
            }
        }
    }

    private static let step = 1.0 / 120
    private static let cell = 28.0, columns = 64, rows = 64, perCell = 10
    private var grid = [Int32](repeating: 0, count: 64 * 64 * 10)
    private var filled = [Int32](repeating: 0, count: 64 * 64)

    func reset() {
        kernels = []
        clock = 0
        nextBurst = 0.35
        last = nil
        popping = true
        posterThere = true
        popped = 0
        landed = 0
    }

    /// On or beside the poster, so drawn over it; the rest is behind it.
    func inFront(_ k: Kernel) -> Bool { k.solid && k.y < bottom }

    func takeEvents() -> (popped: Int, landed: Int) {
        defer { popped = 0; landed = 0 }
        return (popped, landed)
    }

    /// Brings the world up to `date`. After a hiccup it slows down instead of jumping.
    func advance(to date: Date, width w: Double, height h: Double, poster: CGRect) {
        guard w > 50, h > 50 else { return }
        width = w
        height = h
        left = Double(poster.minX); right = Double(poster.maxX)
        top = Double(poster.minY); bottom = Double(poster.maxY)
        var passed = min(0.05, date.timeIntervalSince(last ?? date))
        last = date
        while passed >= Self.step * 0.5 {
            clock += Self.step
            burst()
            tick(Self.step)
            if pot && kernels.contains(where: \.eaten) { kernels.removeAll(where: \.eaten) }
            passed -= Self.step
        }
        if !posterThere {
            for i in kernels.indices where kernels[i].solid && kernels[i].y < bottom { kernels[i].wake() }
        }
    }

    private func burst() {
        if simmering {
            guard popping, clock > nextBurst else { return }
            jumpOut()
            nextBurst = clock + Double.random(in: 1.1...2.8)
            return
        }
        while popping && clock > nextBurst {
            for _ in 0..<Int.random(in: 1...5) { pop() }
            surge = max(0, surge - 1)
            nextBurst += surge > 0 ? 0.035 : clock < 5 ? 0.1 + Double.random(in: 0...0.22) : 0.13 + Double.random(in: 0...0.34)
        }
    }

    /// Everything that lay on the floor flies up again, first what is near the pot, and from now on they pop without a stop.
    func boil() {
        guard simmering else { return }
        simmering = false
        surge = 11
        nextBurst = clock + 0.12
        let middle = (left + right) / 2
        for i in kernels.indices { kernels[i].leap = clock + abs(kernels[i].x - middle) / 1500 + Double.random(in: 0...0.08) }
    }

    /// One, out over the edge and down beside the pot.
    private func jumpOut() {
        guard kernels.count < 70 else { return }
        let g = 1.5 * height, wide = right - left, side: Double = Bool.random() ? 1 : -1
        let scale = Double.random(in: 0.85...1.2) * zoom, x = (left + right) / 2 + side * wide * Double.random(in: 0.05...0.2), y = top + (bottom - top) * 0.16
        let up = (2 * g * Double.random(in: 0.2...0.32) * wide).squareRoot()
        // Fast enough to clear the handle by the time it is back at the edge.
        let vx = side * (wide * 0.56 - abs(x - (left + right) / 2)) / (2 * up / g) * Double.random(in: 1.02...1.4)
        kernels.append(Kernel(x: x, y: y, px: x, py: y, vx: vx, vy: -up, radius: 11.5 * scale, scale: scale,
                              angle: Double.random(in: 0...(2 * .pi)), spin: side * Double.random(in: 3...9), kind: Int.random(in: 0..<16), front: false))
        popped += 1
    }

    private func pop() {
        guard kernels.count < most else { return }
        let g = 1.5 * height, middle = (left + right) / 2, center = (top + bottom) / 2
        // One at a time: two could stop each other up there, and nothing may get stuck on the poster.
        let front = !pot && !kernels.contains { $0.front && $0.y < bottom } && Double.random(in: 0...1) < 0.3
        let scale = Double.random(in: 0.8...1.2) * zoom
        let y = center - 60 + Double.random(in: 0...60)
        let rise = front ? y - top + Double.random(in: 50...170) : 60 + Double.random(in: 0...330)
        let up = (2 * g * rise).squareRoot()
        let air = 2 * up / g
        // One that is to touch the poster flies outward, so its own momentum carries it over the edge.
        let side: Double = Bool.random() ? 1 : -1
        let spread = (Double.random(in: 0...1) + Double.random(in: 0...1) - 1) * width * 0.62
        let wide = right - left
        // Most go over the edge; one in seven falls back in.
        let far = Double.random(in: 0...1) < 0.14 ? Double.random(in: 0...0.2) * wide : wide * 0.58 + Double.random(in: 0...1) * max(20, width * 0.6 - wide * 0.58)
        let vx = front ? side * Double.random(in: 85...160) : pot ? side * far / air : spread / air
        let x = front ? middle + side * Double.random(in: -45...15) : middle + Double.random(in: -45...45)
        kernels.append(Kernel(x: x, y: y, px: x, py: y, vx: vx, vy: -up, radius: 11.5 * scale, scale: scale,
                              angle: Double.random(in: 0...(2 * .pi)), spin: Double.random(in: -8...8), kind: kernels.count % 16, front: front))
        popped += 1
    }

    private func tick(_ h: Double) {
        let g = 1.5 * height, now = clock
        kernels.withUnsafeMutableBufferPointer { k in
            for i in 0..<k.count {
                k[i].px = k[i].x
                k[i].py = k[i].y
                if let at = k[i].leap, at <= now {
                    k[i].leap = nil
                    k[i].out = true
                    k[i].wake()
                    k[i].vy = -(2 * g * height * Double.random(in: 0.12...0.42)).squareRoot()
                    // Under the pot only as high as its bottom, beside it as high as they like.
                    let room = height - bottom - 24
                    if pot && abs(k[i].x - (left + right) / 2) < (right - left) * 0.62 && room > 30 { k[i].vy = -(2 * g * room * Double.random(in: 0.4...0.85)).squareRoot() }
                    k[i].vx = pot ? Double.random(in: -70...70) : (width / 2 - k[i].x) * Double.random(in: 0.1...0.7) + Double.random(in: -90...90)
                    k[i].spin = Double.random(in: -10...10)
                }
                if k[i].asleep { continue }
                k[i].vy += g * h
                k[i].x += k[i].vx * h
                k[i].y += k[i].vy * h
                k[i].angle += k[i].spin * h
                if k[i].front && !k[i].solid && k[i].vy > 0 && k[i].y + k[i].radius < top + 2 { k[i].solid = true }
            }
            for pass in 0..<4 {
                bump(k, first: pass == 0)
                walls(k, first: pass == 0)
                if pot { potWalls(k) }
            }
            for i in 0..<k.count where !k[i].asleep {
                // At rest the speed is what really moved, so a heap doesn't tremble.
                let mx = (k[i].x - k[i].px) / h, my = (k[i].y - k[i].py) / h
                let moved = (mx * mx + my * my).squareRoot()
                if moved < (k[i].vx * k[i].vx + k[i].vy * k[i].vy).squareRoot() {
                    k[i].vx = (mx + k[i].vx) / 2
                    k[i].vy = (my + k[i].vy) / 2
                }
                k[i].still = moved < 14 ? k[i].still + h : 0
                if k[i].still > 0.3 {
                    k[i].asleep = true
                    k[i].vx = 0; k[i].vy = 0; k[i].spin = 0
                }
            }
        }
    }

    private func place(_ x: Double, _ y: Double) -> (Int, Int)? {
        let c = Int((x + 60) / side), r = Int((y + 300) / side)
        return x > -60 && y > -300 && c < Self.columns && r < Self.rows ? (c, r) : nil
    }

    private func bump(_ k: UnsafeMutableBufferPointer<Kernel>, first: Bool) {
        for i in filled.indices { filled[i] = 0 }
        for i in 0..<k.count {
            guard let (c, r) = place(k[i].x, k[i].y) else { continue }
            let at = r * Self.columns + c, n = Int(filled[at])
            if n < Self.perCell {
                grid[at * Self.perCell + n] = Int32(i)
                filled[at] = Int32(n + 1)
            }
        }
        for i in 0..<k.count {
            guard let (c, r) = place(k[i].x, k[i].y) else { continue }
            for rr in max(0, r - 1)...min(Self.rows - 1, r + 1) {
                for cc in max(0, c - 1)...min(Self.columns - 1, c + 1) {
                    let at = rr * Self.columns + cc
                    for n in 0..<Int(filled[at]) {
                        let j = Int(grid[at * Self.perCell + n])
                        if j > i { pair(k, i, j, first) }
                    }
                }
            }
        }
    }

    private func pair(_ k: UnsafeMutableBufferPointer<Kernel>, _ i: Int, _ j: Int, _ first: Bool) {
        if k[i].asleep && k[j].asleep { return }
        // Different planes meet only below the poster; behind it, rising kernels pass each other.
        if k[i].solid != k[j].solid && (k[i].y < bottom || k[j].y < bottom) && posterThere { return }
        if !k[i].solid && !k[j].solid && (k[i].vy < 0 || k[j].vy < 0) && k[i].y < bottom + 20 { return }
        var dx = k[j].x - k[i].x, dy = k[j].y - k[i].y
        let reach = k[i].radius + k[j].radius, d2 = dx * dx + dy * dy
        if d2 >= reach * reach || d2 < 1e-6 { return }
        let d = d2.squareRoot(), over = reach - d
        dx /= d
        dy /= d
        let rx = k[j].vx - k[i].vx, ry = k[j].vy - k[i].vy
        let speed = (rx * rx + ry * ry).squareRoot()
        let enough: Double = k[i].solid && k[j].solid && k[i].y < top ? 60 : 140     // those on the poster are easy to move
        if speed > enough || over > 4 {
            if k[i].asleep { k[i].wake() }
            if k[j].asleep { k[j].wake() }
        }
        let wi: Double = k[i].asleep ? 0 : 1, wj: Double = k[j].asleep ? 0 : 1, sum = wi + wj
        if sum == 0 { return }
        let push = over * 0.9 / sum
        k[i].x -= dx * push * wi
        k[i].y -= dy * push * wi
        k[j].x += dx * push * wj
        k[j].y += dy * push * wj
        guard first else { return }
        let along = rx * dx + ry * dy
        let tx = -dy, ty = dx
        let slip = rx * tx + ry * ty
        if along < 0 {
            let hit = -1.18 * along / sum
            k[i].vx -= hit * dx * wi
            k[i].vy -= hit * dy * wi
            k[j].vx += hit * dx * wj
            k[j].vy += hit * dy * wj
        }
        let rub = -0.35 * slip / sum
        k[i].vx -= rub * tx * wi
        k[i].vy -= rub * ty * wi
        k[j].vx += rub * tx * wj
        k[j].vy += rub * ty * wj
        if wi > 0 { k[i].spin += (-slip / k[i].radius - k[i].spin) * 0.2 }
        if wj > 0 { k[j].spin += (-slip / k[j].radius - k[j].spin) * 0.2 }
    }

    private func walls(_ k: UnsafeMutableBufferPointer<Kernel>, first: Bool) {
        for i in 0..<k.count where !k[i].asleep {
            let r = k[i].radius
            if k[i].y > height - r {
                k[i].y = height - r
                if k[i].vy > 0 { k[i].vy = k[i].vy > 90 ? -k[i].vy * 0.28 : 0 }
                k[i].vx *= 0.9
                k[i].spin += (k[i].vx / r - k[i].spin) * 0.3
            }
            if k[i].x < r - 6 {
                k[i].x = r - 6
                if k[i].vx < 0 { k[i].vx *= -0.3 }
            }
            if k[i].x > width + 6 - r {
                k[i].x = width + 6 - r
                if k[i].vx > 0 { k[i].vx *= -0.3 }
            }
            guard k[i].solid && posterThere else { continue }
            let dx = k[i].x - min(right, max(left, k[i].x)), dy = k[i].y - min(bottom, max(top, k[i].y))
            let d2 = dx * dx + dy * dy
            if d2 >= r * r { continue }
            var ux = 0.0, uy = -1.0, out = r + (k[i].y - top)
            if d2 > 1e-6 {
                let d = d2.squareRoot()
                ux = dx / d
                uy = dy / d
                out = r - d
            } else if out > r * 2 {
                let toLeft = k[i].x < (left + right) / 2
                ux = toLeft ? -1 : 1
                uy = 0
                out = r + (toLeft ? k[i].x - left : right - k[i].x)
            }
            k[i].x += ux * out
            k[i].y += uy * out
            let into = k[i].vx * ux + k[i].vy * uy
            if into < 0 {
                if first && into < -200 { landed += 1 }
                let back = into < -60 ? (uy < -0.7 ? 1.42 : 1.3) : 1.0
                k[i].vx -= back * into * ux
                k[i].vy -= back * into * uy
            }
            if first && uy < -0.7 {
                k[i].spin += (k[i].vx / r - k[i].spin) * 0.3
            }
        }
    }
}
