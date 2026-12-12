import Foundation

/// Directions in the maze, clockwise from north. North is −z in the
/// renderer's world, east +x, south +z, west −x.
enum MazeDirection: Int, CaseIterable {
    case north, east, south, west

    var dx: Int { [0, 1, 0, -1][rawValue] }
    var dy: Int { [-1, 0, 1, 0][rawValue] }
    var right: MazeDirection { MazeDirection(rawValue: (rawValue + 1) % 4)! }
    var left: MazeDirection { MazeDirection(rawValue: (rawValue + 3) % 4)! }
    var opposite: MazeDirection { MazeDirection(rawValue: (rawValue + 2) % 4)! }
}

/// A "perfect" maze (exactly one path between any two cells), carved by a
/// randomized depth-first search. Cells are 1×1 world units; cell (x, y)
/// spans x…x+1 and z = y…y+1.
struct MazeGrid {
    let width: Int
    let height: Int
    /// For each cell (index y·width + x), whether each direction is open.
    private var passages: [[Bool]]

    init(width: Int, height: Int) {
        self.width = max(2, width)
        self.height = max(2, height)
        passages = Array(repeating: [false, false, false, false], count: self.width * self.height)
        carve()
    }

    func isOpen(_ x: Int, _ y: Int, _ direction: MazeDirection) -> Bool {
        guard contains(x, y) else { return false }
        return passages[y * width + x][direction.rawValue]
    }

    func contains(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && y >= 0 && x < width && y < height
    }

    private mutating func carve() {
        var visited = Array(repeating: false, count: width * height)
        var stack = [(0, 0)]
        visited[0] = true
        while let (x, y) = stack.last {
            let choices = MazeDirection.allCases.filter { d in
                let nx = x + d.dx, ny = y + d.dy
                return contains(nx, ny) && !visited[ny * width + nx]
            }
            guard let d = choices.randomElement() else {
                stack.removeLast()
                continue
            }
            let nx = x + d.dx, ny = y + d.dy
            passages[y * width + x][d.rawValue] = true
            passages[ny * width + nx][d.opposite.rawValue] = true
            visited[ny * width + nx] = true
            stack.append((nx, ny))
        }
    }

    /// Every wall, as a segment on the floor plan (start and end corners).
    /// Each cell contributes its north and west walls; the last row and
    /// column also their south and east ones, closing the outside.
    var walls: [(SIMD2<Float>, SIMD2<Float>)] {
        var out: [(SIMD2<Float>, SIMD2<Float>)] = []
        for y in 0..<height {
            for x in 0..<width {
                let fx = Float(x), fy = Float(y)
                if !isOpen(x, y, .north) { out.append((SIMD2(fx, fy), SIMD2(fx + 1, fy))) }
                if !isOpen(x, y, .west) { out.append((SIMD2(fx, fy), SIMD2(fx, fy + 1))) }
                if y == height - 1 { out.append((SIMD2(fx, fy + 1), SIMD2(fx + 1, fy + 1))) }
                if x == width - 1 { out.append((SIMD2(fx + 1, fy), SIMD2(fx + 1, fy + 1))) }
            }
        }
        return out
    }
}

/// Walks the maze by keeping its right hand on the wall. In a perfect maze
/// that visits every cell in turn, so it always reaches the exit — but it
/// wanders on the way, as if exploring.
struct MazeWalker {

    enum Step: Equatable {
        /// Turn a quarter: +1 right, −1 left.
        case turn(Int)
        /// Walk one cell forward.
        case move
        /// Walk partway into the exit cell, up to the smiley, and stop.
        case approach
    }

    private(set) var x = 0
    private(set) var y = 0
    private(set) var facing: MazeDirection
    let exit: (x: Int, y: Int)

    init(grid: MazeGrid) {
        exit = (grid.width - 1, grid.height - 1)
        facing = MazeDirection.allCases.first { grid.isOpen(0, 0, $0) } ?? .east
    }

    /// The next few steps from where the walker stands.
    func plan(in grid: MazeGrid) -> [Step] {
        var steps: [Step]
        let heading: MazeDirection
        if grid.isOpen(x, y, facing.right) {
            steps = [.turn(1)]; heading = facing.right
        } else if grid.isOpen(x, y, facing) {
            steps = []; heading = facing
        } else if grid.isOpen(x, y, facing.left) {
            steps = [.turn(-1)]; heading = facing.left
        } else {
            steps = [.turn(1), .turn(1)]; heading = facing.opposite
        }
        let reachesExit = x + heading.dx == exit.x && y + heading.dy == exit.y
        steps.append(reachesExit ? .approach : .move)
        return steps
    }

    /// Records a finished step.
    mutating func complete(_ step: Step) {
        switch step {
        case .turn(let quarter):
            facing = quarter > 0 ? facing.right : facing.left
        case .move:
            x += facing.dx; y += facing.dy
        case .approach:
            break
        }
    }
}
