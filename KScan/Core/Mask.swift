import CoreGraphics

/// Which parts of an upright picture belong to the object.
struct Mask: Equatable {
    let width: Int
    let height: Int
    private(set) var inside: [Bool]

    init(width: Int, height: Int, inside: [Bool]) {
        precondition(inside.count == width * height)
        self.width = width
        self.height = height
        self.inside = inside
    }

    /// Shrinks the picture so its long side is at most `longSide`, then keeps everything at least half white.
    init?(_ image: CGImage, longSide: Int = 256) {
        let scale = min(1, Double(longSide) / Double(max(image.width, image.height)))
        let width = max(1, Int(Double(image.width) * scale)), height = max(1, Int(Double(image.height) * scale))
        var bytes = [UInt8](repeating: 0, count: width * height)
        let drawn = bytes.withUnsafeMutableBytes { memory -> Bool in
            guard let context = CGContext(data: memory.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.init(width: width, height: height, inside: bytes.map { $0 >= 128 })
    }

    func has(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && y >= 0 && x < width && y < height && inside[y * width + x]
    }

    func contains(_ upright: CGPoint) -> Bool {
        has(Int((upright.x * CGFloat(width)).rounded(.down)), Int((upright.y * CGFloat(height)).rounded(.down)))
    }

    /// True only away from the edge, where depth readings often mix the object with what is behind it.
    func containsWell(_ upright: CGPoint, margin: Int = 3) -> Bool {
        let x = Int((upright.x * CGFloat(width)).rounded(.down)), y = Int((upright.y * CGFloat(height)).rounded(.down))
        return has(x, y) && has(x - margin, y) && has(x + margin, y) && has(x, y - margin) && has(x, y + margin)
    }

    /// Share of the picture that is inside, 0 to 1.
    var coverage: Double { Double(inside.lazy.filter { $0 }.count) / Double(max(1, inside.count)) }

    var touchesEdge: Bool {
        (0..<width).contains { has($0, 0) || has($0, height - 1) } || (0..<height).contains { has(0, $0) || has(width - 1, $0) }
    }

    /// The inside pixel nearest to a spot, so a hollow object is still found from its own surface.
    func nearestInside(to upright: CGPoint) -> CGPoint? {
        if containsWell(upright) { return upright }
        let tx = Double(upright.x) * Double(width), ty = Double(upright.y) * Double(height)
        var best: (distance: Double, x: Int, y: Int)?
        for y in 0..<height {
            for x in 0..<width where inside[y * width + x] {
                let dx = Double(x) + 0.5 - tx, dy = Double(y) + 0.5 - ty
                // Prefer a spot away from the edge, so the next look starts safely on the object.
                let point = CGPoint(x: (Double(x) + 0.5) / Double(width), y: (Double(y) + 0.5) / Double(height))
                let distance = dx * dx + dy * dy + (containsWell(point) ? 0 : 400)
                if distance < (best?.distance ?? .infinity) { best = (distance, x, y) }
            }
        }
        return best.map { CGPoint(x: (Double($0.x) + 0.5) / Double(width), y: (Double($0.y) + 0.5) / Double(height)) }
    }

    /// Separate patches, largest first. Specks smaller than 3% of the largest are dropped.
    func pieces() -> [Mask] {
        var seen = [Bool](repeating: false, count: inside.count)
        var found: [[Int]] = []
        for start in inside.indices where inside[start] && !seen[start] {
            var patch = [start], next = 0
            seen[start] = true
            while next < patch.count {
                let at = patch[next], x = at % width
                next += 1
                for (step, allowed) in [(-1, x > 0), (1, x < width - 1), (-width, at >= width), (width, at < inside.count - width)]
                where allowed && inside[at + step] && !seen[at + step] {
                    seen[at + step] = true
                    patch.append(at + step)
                }
            }
            found.append(patch)
        }
        found.sort { $0.count > $1.count }
        let smallest = (found.first?.count ?? 0) * 3 / 100
        return found.filter { $0.count > smallest }.map { patch in
            var only = [Bool](repeating: false, count: inside.count)
            for at in patch { only[at] = true }
            return Mask(width: width, height: height, inside: only)
        }
    }

    /// The outer edge of each patch as a smooth closed line, clockwise, in upright positions.
    func outlines() -> [[CGPoint]] {
        pieces().compactMap { $0.trace() }
    }

    /// Walks along the pixel edges with the object always on the right.
    private func trace() -> [CGPoint]? {
        guard let first = inside.firstIndex(of: true) else { return nil }
        let start = (x: first % width, y: first / width)
        var x = start.x, y = start.y, dx = 1, dy = 0
        var points: [CGPoint] = []
        let limit = inside.count * 4
        repeat {
            points.append(CGPoint(x: x, y: y))
            x += dx
            y += dy
            let right: Bool, left: Bool
            switch (dx, dy) {
            case (1, 0): (right, left) = (has(x, y), has(x, y - 1))
            case (0, 1): (right, left) = (has(x - 1, y), has(x, y))
            case (-1, 0): (right, left) = (has(x - 1, y - 1), has(x - 1, y))
            default: (right, left) = (has(x, y - 1), has(x - 1, y - 1))
            }
            if !right {
                (dx, dy) = (-dy, dx)
            } else if left {
                (dx, dy) = (dy, -dx)
            }
        } while !(x == start.x && y == start.y && dx == 1 && dy == 0) && points.count < limit
        return Self.smooth(points).map { CGPoint(x: $0.x / CGFloat(width), y: $0.y / CGFloat(height)) }
    }

    private static func smooth(_ points: [CGPoint], reach: Int = 3, target: Int = 220) -> [CGPoint] {
        let count = points.count
        guard count > reach * 4 else { return points }
        let step = max(1, count / target)
        return stride(from: 0, to: count, by: step).map { at in
            var sum = CGPoint.zero
            for offset in -reach...reach {
                let point = points[(at + offset + count) % count]
                sum.x += point.x
                sum.y += point.y
            }
            let total = CGFloat(reach * 2 + 1)
            return CGPoint(x: sum.x / total, y: sum.y / total)
        }
    }
}
