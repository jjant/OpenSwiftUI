// Hosts a view for a page: lays it out, sends it touches, and gives each frame as SVG.
//
// Everything used here (ViewGraph, ViewRendererHost, DisplayList, EventBindingManager...) is a `package`
// declaration of OpenSwiftUICore: `@testable import` reaches it. Modelled on that module's own
// StdoutRendererHost.
import Foundation
@_spi(ForOpenSwiftUIOnly) @_spi(StdoutRenderer) @_spi(DisplayList_ViewSystem) @testable import OpenSwiftUICore
@testable import OpenSwiftUI

final class WebHost<Content: View>: ViewRendererHost, ViewGraphRenderDelegate, EventGraphHost {
    typealias RootView = ModifiedContent<Content, HitTestBindingModifier>

    let viewGraph: ViewGraph
    let renderer: DisplayList.ViewRenderer
    let eventBindingManager = EventBindingManager()
    var rootView: Content
    let environment: EnvironmentValues
    let surface: CGSize
    let safeArea: EdgeInsets

    var currentTimestamp: Time = .zero
    var propertiesNeedingUpdate: ViewRendererHostProperties = .all
    var renderingPhase: ViewRenderingPhase = .none
    var externalUpdateCount: Int = .zero
    var updateRequests = 0

    init(rootView: Content, environment: EnvironmentValues, surface: CGSize, safeArea: EdgeInsets) {
        self.rootView = rootView
        self.environment = environment
        self.surface = surface
        self.safeArea = safeArea
        Update.begin()
        // `.viewResponders` is what makes hit testing and gestures available.
        viewGraph = ViewGraph(rootViewType: RootView.self, requestedOutputs: [.displayList, .layout, .viewResponders])
        renderer = DisplayList.ViewRenderer(platform: .init(definition: WebPlatformViewDefinition.self))
        var options = _RendererConfiguration.StdoutOptions()
        options.surface = surface
        options.isSilent = true
        renderer.configuration = .stdout(options)
        renderer.host = self
        eventBindingManager.host = self
        initializeViewGraph()
        Update.end()
    }

    func updateRootView() { viewGraph.setRootView(Self.makeRootView(rootView)) }
    func updateEnvironment() { viewGraph.setEnvironment(environment) }
    func updateTransform() { viewGraph.invalidateTransform() }
    func updateSize() { viewGraph.setProposedSize(surface) }
    func updateSafeArea() { viewGraph.setSafeAreaInsets(safeArea) }
    func updateContainerSize() { viewGraph.setContainerSize(.fixed(surface)) }
    func updateFocusStore() {}
    func updateFocusedItem() {}
    func updateFocusedValues() {}
    func updateAccessibilityEnvironment() {}

    func `as`<T>(_ type: T.Type) -> T? {
        if ViewGraphRenderDelegate.self == T.self {
            return unsafeBitCast(self as any ViewGraphRenderDelegate, to: T.self)
        } else if DisplayList.ViewRenderer.self == T.self {
            return unsafeBitCast(renderer, to: T.self)
        } else if EventGraphHost.self == T.self {
            return unsafeBitCast(self as any EventGraphHost, to: T.self)
        } else {
            return nil
        }
    }

    func requestUpdate(after delay: Double) { updateRequests += 1 }

    var renderingRootView: AnyObject { self }

    func updateRenderContext(_ context: inout ViewGraphRenderContext) {
        context.contentsScale = 1.0
        context.opaqueBackground = false
    }

    func withMainThreadRender(wasAsync: Bool, _ body: () -> Time) -> Time { body() }

    // EventGraphHost: the rest (responderNode, sendEvents, resetEvents...) comes from ViewRendererHost.
    var focusedResponder: ResponderNode? { nil }
}

private final class WebPlatformViewDefinition: PlatformViewDefinition, @unchecked Sendable {
    override class var system: PlatformViewDefinition.System { .caLayer }
}

@MainActor
public final class WebView<Content: View> {
    private let host: WebHost<Content>
    private var eventSerial = 0
    private var lastVersion = ""
    public let size: CGSize

    /// `safeArea`: what the screen keeps clear at its edges, as a phone's bars and corners do.
    /// `displayScale`: pixels to a point, which the engine rounds every frame to: a phone's three.
    public init(
        _ view: Content, width: CGFloat = 320, height: CGFloat = 240, safeArea: EdgeInsets = EdgeInsets(),
        displayScale: CGFloat = 3
    ) {
        size = CGSize(width: width, height: height)
        var environment = EnvironmentValues()
        environment.displayScale = displayScale
        host = WebHost(rootView: view, environment: environment, surface: size, safeArea: safeArea)
    }

    /// How long an update stands for when it isn't said: a screen's refresh.
    public var refresh = 1.0 / 60.0

    /// Advances time by `interval` (a refresh if it isn't said) and updates the view graph.
    public func step(_ interval: Double? = nil) {
        let interval = interval ?? refresh
        host.render(interval: interval, targetTimestamp: nil)
        // What takes touches is brought up to date with what was drawn: the engine does it only
        // when it's asked, and the touch that asks is tested against what was there before.
        _ = host.responderNode
        AfterUpdate.run(passed: interval)
    }

    /// How many touches were only taken at a second try: the engine's first test of a place after
    /// the views changed can miss.
    public private(set) var secondTries = 0

    /// Updates until nothing asks for another update, or `most` times: state set while
    /// rendering (a size read back, a preference) takes a few rounds to settle.
    public func settle(most: Int = 12) {
        for _ in 0..<most {
            let before = host.updateRequests
            step()
            if host.updateRequests == before { break }
        }
    }

    /// The frame as an SVG picture, `scale` pixels to a point.
    public func svg(scale: CGFloat = 1, background: String? = "#FFFFFF") -> SceneSVG {
        step()
        let (list, _) = host.viewGraph.displayList()
        return list.svg(size: size, scale: scale, background: background)
    }

    /// The text and symbols on the screen now, in the order they're drawn.
    public func marks() -> [Mark] {
        svg().marks
    }

    /// The topmost thing on the screen with this label that shows at all (the last drawn: what
    /// a finger would reach): text by its words, a symbol as `symbol:<name>`.
    public func find(_ label: String) -> Mark? {
        marks().last { $0.label == label && !$0.shown.isEmpty && $0.shown.width > 0 && $0.shown.height > 0 }
    }

    /// Replaces the root view (new input values), as a parent view would.
    public func setRootView(_ view: Content) {
        host.rootView = view
        host.invalidateProperties(.rootView)
    }

    /// A finger on the screen, as a phone sends it: what a drag listens for, and a tap too.
    private func touch(_ phase: EventPhase, at point: CGPoint) -> TouchEvent {
        TouchEvent(
            timestamp: .systemUptime, phase: phase, location: point, globalLocation: point, radius: 0, force: 0,
            maximumPossibleForce: 0, modifiers: [], altitude: .zero, azimuth: .zero, touchType: .direct)
    }

    /// Sends a touch's start. If nothing takes it, once more: the engine's first test of a place
    /// after the views changed can miss what's there (the second finds it).
    private func begin(at point: CGPoint) -> (EventID, Bool) {
        for attempt in 0..<2 {
            eventSerial += 1
            let id = EventID(type: TouchEvent.self, serial: eventSerial)
            if !host.eventBindingManager.send([id: touch(.began, at: point)]).isEmpty {
                secondTries += attempt
                return (id, true)
            }
            _ = host.eventBindingManager.send([id: touch(.ended, at: point)])
            step()
        }
        eventSerial += 1
        return (EventID(type: TouchEvent.self, serial: eventSerial), false)
    }

    /// A press and release at a point of the surface. Returns whether a responder took the press.
    @discardableResult
    public func tap(at point: CGPoint) -> Bool {
        let (id, took) = begin(at: point)
        if took {
            _ = host.eventBindingManager.send([id: touch(.ended, at: point)])
        }
        return took
    }

    /// A press at `from`, moved to `to` in `steps` moves with a frame between them, and let go.
    /// `each` runs after every move: to take a picture of it.
    @discardableResult
    public func drag(from: CGPoint, to: CGPoint, steps: Int = 8, each: (() -> Void)? = nil) -> Bool {
        let (id, took) = begin(at: from)
        guard took else { return false }
        for index in 1...max(steps, 1) {
            let along = CGFloat(index) / CGFloat(max(steps, 1))
            let point = CGPoint(x: from.x + (to.x - from.x) * along, y: from.y + (to.y - from.y) * along)
            _ = host.eventBindingManager.send([id: touch(.active, at: point)])
            step()
            each?()
        }
        _ = host.eventBindingManager.send([id: touch(.ended, at: to)])
        return true
    }
}

// MARK: A page in charge

/// For a page that has the screen and the finger: the touch comes a step at a time, and a frame
/// is only written when what's drawn has changed.
extension WebView {
    /// A finger came down. Its number, for what it does next; none if nothing took it.
    public func down(at point: CGPoint) -> Int? {
        let (id, took) = begin(at: point)
        return took ? id.serial : nil
    }

    public func move(_ finger: Int, to point: CGPoint) {
        _ = host.eventBindingManager.send([EventID(type: TouchEvent.self, serial: finger): touch(.active, at: point)])
    }

    public func up(_ finger: Int, at point: CGPoint) {
        _ = host.eventBindingManager.send([EventID(type: TouchEvent.self, serial: finger): touch(.ended, at: point)])
    }

    /// The screen refreshed, `passed` seconds after the last time: the frame, if it's another.
    public func refreshed(passed: Double) -> SceneSVG? {
        step(passed)
        let (list, version) = host.viewGraph.displayList()
        let value = String(describing: version)
        guard value != lastVersion else { return nil }
        lastVersion = value
        return list.svg(size: size, scale: 1, background: "#FFFFFF")
    }
}
