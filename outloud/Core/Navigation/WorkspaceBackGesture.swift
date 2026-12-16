import SwiftUI

struct WorkspaceBackGesture: NSViewRepresentable {
    let enabled: Bool
    let onUpdate: (CGFloat) -> Void
    let onBack: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let coordinator = context.coordinator
        coordinator.view = view
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .rightMouseDown, .keyDown]) { [weak coordinator] event in
            guard let coordinator else { return event }
            return coordinator.handle(event)
        }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.configuration = self
        if !enabled { context.coordinator.reset() }
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
        coordinator.reset()
    }

    final class Coordinator {
        weak var view: NSView?
        var monitor: Any?
        var configuration: WorkspaceBackGesture?
        private var tracking = false
        private var vertical = false
        private var travel: CGFloat = 0
        private var lastEvent: TimeInterval?
        private var timeout: DispatchWorkItem?

        func reset() {
            timeout?.cancel()
            timeout = nil
            let wasTracking = tracking
            tracking = false
            vertical = false
            travel = 0
            lastEvent = nil
            if wasTracking, let onUpdate = configuration?.onUpdate {
                DispatchQueue.main.async { [weak self] in
                    if self?.tracking != true { onUpdate(0) }
                }
            }
        }

        func handle(_ event: NSEvent) -> NSEvent? {
            guard event.type == .scrollWheel, let configuration, configuration.enabled,
                  let window = view?.window, window.isKeyWindow, window.attachedSheet == nil, !(window.firstResponder is NSTextView),
                  event.window == nil || window === event.window else {
                reset()
                return event
            }
            guard event.hasPreciseScrollingDeltas else { return event }
            let phase = event.phase
            guard !phase.isEmpty else { return event }
            if phase.contains(.ended) || phase.contains(.cancelled) {
                let handled = tracking
                let goBack = handled && travel >= 80 && phase.contains(.ended)
                reset()
                if goBack { DispatchQueue.main.async { configuration.onBack() } }
                return handled ? nil : event
            }
            guard event.momentumPhase.isEmpty else { return event }
            if phase.contains(.began) || phase.contains(.mayBegin) ||
                lastEvent.map({ event.timestamp - $0 > 0.5 }) == true {
                reset()
            }
            lastEvent = event.timestamp
            let x = event.scrollingDeltaX, y = event.scrollingDeltaY
            if !tracking && abs(y) > max(2, abs(x)) { vertical = true }
            if !tracking && !vertical && x > 1.5 && x > abs(y) * 1.5 { tracking = true }
            guard tracking else { return event }
            travel = min(140, max(0, travel + x))
            configuration.onUpdate(min(1, travel / 80))
            timeout?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.reset() }
            timeout = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
            return nil
        }
    }
}
