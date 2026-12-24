import ComposableArchitecture
import CoreGraphics
import Foundation
import Testing
@testable import ScreenGuide

/// Made-up apps with real identifiers, because the identifier decides what is allowed.
enum SkyFixture {
    // The names of the running apps differ from what a model would call them, so that a leaked one can be told.
    static let notes = ActFixture.context
    static let calculator = ScreenGuideContext(pid: 77, appName: "Rechner", windowID: 8, displayID: 1, bundleID: "com.apple.calculator")
    static let textEdit = ScreenGuideContext(pid: 78, appName: "Schreiber", windowID: 9, displayID: 1, bundleID: "com.apple.TextEdit")
    static let safari = ScreenGuideContext(pid: 79, appName: "Surfer", windowID: 10, displayID: 1, bundleID: "com.apple.Safari")
    static let terminal = ScreenGuideContext(pid: 66, appName: "Konsole", windowID: 6, displayID: 1, bundleID: "com.apple.Terminal")
    static let own = ScreenGuideContext(pid: 0, appName: "", windowID: nil, displayID: 1, bundleID: "jacklandrin.OnlySwitch")
    static let contexts = [notes, calculator, textEdit, safari, terminal]

    static let installed = [
        AppFixture.app("com.apple.Notes", "Notes", "备忘录", pid: 42),
        AppFixture.app("com.apple.calculator", "Calculator", "计算器"),
        AppFixture.app("com.apple.TextEdit", "TextEdit", "文本编辑", pid: 78),
        AppFixture.app("com.apple.Safari", "Safari", pid: 79),
        AppFixture.app("com.apple.Terminal", "Terminal", "终端", pid: 66),
        AppFixture.app("com.apple.systempreferences", "System Settings", "系统设置"),
        AppFixture.app("com.1password.1password", "1Password"),
        AppFixture.app("com.apple.finder", "Finder", pid: 80, canQuit: false),
        AppFixture.app("com.adobe.ps25", "Adobe Photoshop 2025"),
        AppFixture.app("com.adobe.ps26", "Adobe Photoshop 2026"),
    ]

    static func windowless(_ context: ScreenGuideContext) -> ScreenGuideContext {
        var context = context
        context.windowID = nil
        return context
    }

    static func open(_ name: String) -> String { ActFixture.step(#""type":"open_app","name":"\#(name)","reason":"R""#) }
    static func quit(_ name: String) -> String { ActFixture.step(#""type":"quit_app","name":"\#(name)","reason":"R""#) }

    /// Enough named controls to need no picture, and all of them in this app.
    static func look(in context: ScreenGuideContext, _ content: String) -> ScreenGuideObservation {
        var seen = ActFixture.observation(
            ["One", "Two", "Three"].map { ActFixture.button($0) }
                + [ActFixture.button(content) { $0.role = "AXStaticText"; $0.actions = [] }],
            bundleID: context.bundleID
        )
        for index in seen.elements.indices { seen.elements[index].facts.pid = context.pid }
        seen.windowID = context.windowID ?? 0
        seen.windowTitle = "Title of \(context.appName)"
        return seen
    }
}

extension ActWorld {
    /// Behaves like the real clients: denied apps, apps behind others and apps without a window cannot be looked at, and
    /// opening an app brings it to the front. Every look finds a change, unless `isStill`.
    static func mac(front: ScreenGuideContext? = SkyFixture.notes, isStill: Bool = false) -> ActWorld {
        let world = ActWorld()
        world.front.setValue(front)
        world.apps.setValue(SkyFixture.installed)
        world.onObserve.setValue { [front = world.front] context, generation in
            if ScreenGuideActPolicy.isDenied(bundleID: context.bundleID, own: nil) { throw ScreenGuideActEnd.blocked(.deniedApp) }
            guard let current = front.value, current.pid == context.pid else { throw ScreenGuideActEnd.blocked(.leftApp) }
            guard current.windowID != nil else { throw ScreenGuideActEnd.windowUnavailable }
            return SkyFixture.look(in: current, isStill ? "Still" : "Look \(generation)")
        }
        world.onApp.setValue { [front = world.front, calls = world.calls] app in
            if calls.value.last(where: { $0.hasPrefix("open ") || $0.hasPrefix("quit ") })?.hasPrefix("quit ") == true { return .didQuit }
            front.setValue(SkyFixture.contexts.first { $0.bundleID == app.bundleID })
            return .opened
        }
        return world
    }

    /// Opening, quitting, steps in an app.
    var deeds: [String] { calls.value.filter { ["open ", "quit ", "perform "].contains(where: $0.hasPrefix) } }
}

extension ActRun {
    /// A run that begins in the app in front of this Mac.
    static func on(
        _ world: ActWorld, goal: String = "Do the sum", isUnattended: Bool = true, change: (inout Feature.State) -> Void = { _ in }
    ) -> ActRun {
        ActRun(world, goal: goal, isUnattended: isUnattended) { state in
            if let front = world.front.value { state.context = front }
            change(&state)
        }
    }

    var outcomes: [ScreenGuideStepOutcome] { store.state.records.map(\.outcome) }
    var isRunning: Bool { store.state.isRunning }
    /// Everything of a request that leaves the Mac as text, or an empty text for one that was never made.
    func sent(_ request: Int) -> String {
        guard let request = model.requests.value.dropFirst(request - 1).first else { return "" }
        return request.systemInstructions + "\n" + request.prompt
    }

    /// The whole reply to a request.
    func reply(_ request: Int = 1, _ lines: String...) {
        model.write(lines.map { $0 + "\n" }.joined(), to: request)
        model.finish(request)
    }

    /// Waits for the preview of an app step and lets it begin.
    func passApp(_ call: String, _ generation: Int, sourceLocation: SourceLocation = #_sourceLocation) async {
        await until("the preview of \(call)", sourceLocation: sourceLocation) { isPreviewing && shown == ID(generation) }
        #expect(!world.calls.value.contains(call), sourceLocation: sourceLocation)
        await advance(Feature.previewTime)
        await until(call, sourceLocation: sourceLocation) { world.calls.value.contains(call) }
        await settle()
    }

    /// Gives an app the time it needs to come to the front with a window.
    func looked(_ count: Int, sourceLocation: SourceLocation = #_sourceLocation) async {
        for _ in 0..<120 where !isLost && isRunning && model.requests.value.count < count { await advance(.milliseconds(100)) }
        await asked(count, sourceLocation: sourceLocation)
    }
}
