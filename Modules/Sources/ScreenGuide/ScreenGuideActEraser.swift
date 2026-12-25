import Foundation

/// Whether an eraser is in use. What is drawn then deletes, so the user is always asked.
///
/// Two things tell: a step of the run chose it, or the app shows it as the selected tool, because someone chose it earlier.
/// Where neither is known and the user speaks of erasing, a drawing asks as well.
struct ScreenGuideActEraser: Equatable, Sendable {
    /// Where the steps begin that came after an eraser was in use.
    private struct Start: Equatable, Sendable {
        var record: Int
        var message: Int
        var role: String?
        var pid: Int32
        var isCertain = true
    }

    private struct Erased: Equatable, Sendable {
        var message: Int
        var pid: Int32
    }

    /// How far the erasing is that the latest message asks for.
    enum Phase: Equatable { case waiting, erased, putAway }

    private var seen: Start?
    /// The apps that showed whether an eraser is selected.
    private var known: Set<Int32> = []
    /// The latest message for which something was drawn with an eraser, and the app.
    private var erased: Erased?
    /// Earlier steps say nothing about the tool in hand: the user may have chosen another one between two runs.
    private var trusted = 0

    /// A new run goes on after these steps. What tells that an eraser is in use stays.
    mutating func takeUp(after records: [ScreenGuideActRecord]) {
        known = []
        trusted = records.count
    }

    /// Takes what a look shows. An eraser that is seen again keeps its beginning, so that a drawing made with it still counts.
    mutating func look(at observation: ScreenGuideObservation, after records: [ScreenGuideActRecord], message: Int) {
        // Only the state of a tool counts, not a slider for the eraser's size.
        let states = observation.elements.map(\.facts).filter {
            ["AXCheckBox", "AXRadioButton"].contains($0.role) && ["0", "1"].contains($0.value)
                && ScreenGuideDeletion.namesEraser($0.labels + [$0.identifier])
        }
        guard !states.isEmpty else { return }
        known.formUnion(states.map(\.pid))
        guard let selected = states.first(where: { $0.value == "1" }) else {
            if let pid = seen?.pid, states.contains(where: { $0.pid == pid }) { seen = nil }
            return
        }
        if seen?.message == message, start(in: records, unknownEndsIt: false) != nil { return }
        seen = Start(record: records.count, message: message, role: selected.role, pid: selected.pid)
    }

    /// Something was drawn, or may have been.
    mutating func drew(after records: [ScreenGuideActRecord], message: Int, pid: Int32) {
        if isInUse(after: records) { erased = Erased(message: message, pid: pid) }
    }

    /// Whether what is drawn now may erase: an eraser was chosen, and nothing since then that may be another tool.
    func isInUse(after records: [ScreenGuideActRecord]) -> Bool { start(in: records, unknownEndsIt: false) != nil }

    /// Whether a drawing in this app has to be confirmed as a deletion.
    func mayErase(after records: [ScreenGuideActRecord], messages: [String], pid: Int32) -> Bool {
        if isInUse(after: records) { return true }
        // An eraser that was chosen before the run may be hidden with the other tools.
        return ScreenGuideDeletion.isAsked(in: messages) && !known.contains(pid)
            && !records.dropFirst(trusted).contains { $0.step.facts.pid == pid && Self.mayBeTool($0) }
    }

    /// Nil when the latest message asks for no erasing, or nothing is known to tell the model.
    func phase(after records: [ScreenGuideActRecord], messages: [String], pid: Int32) -> Phase? {
        guard let latest = messages.last, ScreenGuideDeletion.isAsked(in: [latest]) else { return nil }
        let start = start(in: records, unknownEndsIt: true)
        if let erased, erased.message == messages.count {
            return erased.pid != pid ? nil : isInUse(after: records) ? .erased : .putAway
        }
        guard let start, start.message == messages.count, start.isCertain else { return nil }
        // The model went another way, such as the menu's delete command.
        let isElsewhere = records.dropFirst(start.record).contains { later in
            switch later.step.operation {
            case .draw: ![.notCanvas, .failed, .notDone].contains(later.outcome)
            case .choose, .openApp, .quitApp: true
            default: false
            }
        }
        return isElsewhere ? nil : .waiting
    }

    /// Closing the tools or choosing a width does not put the eraser away, and neither does what was not done for certain.
    /// `unknownEndsIt`: whether a control Accessibility does not know may be another tool. Never when it is about asking the user.
    private func start(in records: [ScreenGuideActRecord], unknownEndsIt: Bool) -> Start? {
        let chosen = records.lastIndex { Self.isChoice($0) && Self.isEraser($0.step) }.map { index in
            Start(
                record: index + 1, message: records[index].message, role: Self.role(of: records[index].step), pid: records[index].step.facts.pid,
                isCertain: !Self.notTaken.contains(records[index].outcome)
            )
        }
        return [chosen, seen].compactMap(\.self).filter { start in
            !records.dropFirst(start.record).contains { later in
                guard Self.isChoice(later), later.step.facts.pid == start.pid, !Self.notTaken.contains(later.outcome), later.outcome != .unconfirmed else { return false }
                // Another tool is the same kind of control.
                guard let role = start.role, let other = Self.role(of: later.step) else { return unknownEndsIt }
                return role == other && !Self.isEraser(later.step)
            }
        }.max { $0.record < $1.record }
    }

    private static let notTaken: Set<ScreenGuideStepOutcome> = [.failed, .notDone, .leftToUser, .notMoved]

    private static func isChoice(_ record: ScreenGuideActRecord) -> Bool {
        switch record.step.operation {
        case .press, .choose, .click: true
        default: false
        }
    }

    /// Not a click on the canvas or on something unknown, nothing that opened or closed the tools, and nothing uncertain.
    private static func mayBeTool(_ record: ScreenGuideActRecord) -> Bool {
        guard isChoice(record), !notTaken.contains(record.outcome), ![.unconfirmed, .windowChanged].contains(record.outcome),
              let role = role(of: record.step) else { return false }
        return !ScreenGuideActPolicy.canvasRoles.contains(role)
    }

    private static func isEraser(_ step: ScreenGuideStep) -> Bool {
        let pointed = step.pointed.compactMap(\.self).flatMap { $0.labels + [$0.identifier] }
        return ScreenGuideDeletion.namesEraser(step.facts.labels + [step.facts.identifier] + pointed)
    }

    /// Nil where a click hit something Accessibility does not know.
    private static func role(of step: ScreenGuideStep) -> String? {
        guard case .click = step.operation else { return step.facts.role }
        return step.pointed.first?.map(\.role)
    }
}
