import AISwitchCore

/// One run through the seven manual-check settings, for the guided-review sheet. The session is
/// ephemeral: it lives in memory for one app run and is never persisted, so a relaunch starts over
/// from the saved answers alone.
struct GuidedReviewSession: Equatable, Sendable {
    /// The review steps: the settings AI Switch can't read, in stable map order.
    static let steps: [ExposureReaderID] = ExposureReaderID.allCases.filter(\.needsUserCheck)

    /// Steps shown this run; where a reopened sheet resumes is derived from it. Never persisted.
    private(set) var visited: Set<ExposureReaderID>
    private(set) var index: Int

    /// A fresh session starts at the first step without a live saved answer, or at the start when
    /// every step already has one, so the answers can be reviewed.
    init(answered: Set<ExposureReaderID>) {
        visited = []
        index = Self.steps.firstIndex { !answered.contains($0) } ?? 0
    }

    var current: ExposureReaderID { Self.steps[index] }
    /// The 1-based position, for "N of 7".
    var stepNumber: Int { index + 1 }
    var isFirst: Bool { index == 0 }

    /// Repositions a reopened sheet: the first unvisited step, or the first unresolved step when
    /// every step was visited, or the start when nothing is left to resolve.
    mutating func resume(resolved: Set<ExposureReaderID>) {
        if let unvisited = Self.steps.firstIndex(where: { !visited.contains($0) }) {
            index = unvisited
        } else if let unresolved = Self.steps.firstIndex(where: { !resolved.contains($0) }) {
            index = unresolved
        } else {
            index = 0
        }
    }

    /// Records the current step as visited and moves to the next one, staying on the last step.
    mutating func markVisitedAndAdvance() {
        visited.insert(current)
        if index < Self.steps.count - 1 { index += 1 }
    }

    /// Moves one step back; the visited set and any saved answers are untouched.
    mutating func back() {
        if index > 0 { index -= 1 }
    }
}
