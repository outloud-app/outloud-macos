import SwiftUI
import AppKit
import QuartzCore

struct WelcomeWindowSurface: NSViewRepresentable {
    @Environment(\.colorScheme) private var scheme
    var blending: NSVisualEffectView.BlendingMode = .behindWindow
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = blending
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.blendingMode = blending
        view.alphaValue = scheme == .dark ? 1 : 0.72
    }
}

/// Keep destination content stable during motion and lock chooser sizing at rest.
@MainActor @Observable final class WorkspaceWindowSizing {
    var fixedSize: NSSize?
    var presentationSize: NSSize?
    var isTransitioning = false
}

private struct WorkspaceWindowBackground: ViewModifier {
    var showingStarter: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.containerBackground(showingStarter ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(.clear), for: .window)
        }
        else { content }
    }
}

/// Both ways into setup must allow intermediate sizes. Otherwise SwiftUI
/// applies the form's minimum size before AppKit can animate the frame.
struct ProjectWindowLayout: ViewModifier {
    let starter: Bool
    let setup: Bool
    let workspace: Bool

    func body(content: Content) -> some View {
        let sizing = ProjectWindowMorph.sizing
        let minimum = workspace && !sizing.isTransitioning ? CGSize(width: 1180, height: 740) : .zero
        let fixed = sizing.fixedSize
        content
            .frame(width: sizing.presentationSize?.width, height: sizing.presentationSize?.height)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .allowsHitTesting(!sizing.isTransitioning)
            .frame(minWidth: fixed?.width ?? minimum.width, maxWidth: fixed?.width ?? .infinity,
                   minHeight: fixed?.height ?? minimum.height, maxHeight: fixed?.height ?? .infinity)
            .background { if setup { Palette.background.ignoresSafeArea() } }
            .modifier(WorkspaceWindowBackground(showingStarter: starter))
    }
}

/// Resize only when entering/leaving the chooser, preserving user resizing within either view.
struct WorkspaceWindowMode: NSViewRepresentable {
    static let panelCornerRadius: CGFloat = 16
    var choosing: Bool
    var creating = false
    var preparing = false
    var activating = false

    final class Coordinator: NSObject {
        var intendedMode: Int?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        let mode = activating ? 4 : preparing ? 3 : creating ? 2 : choosing ? 1 : 0
        let coordinator = context.coordinator
        coordinator.intendedMode = mode
        DispatchQueue.main.async {
            guard coordinator.intendedMode == mode, let window = view.window else { return }
            guard ProjectWindowMorph.enter(mode: mode, window: window) else { return }
            let initial = ProjectWindowMorph.isInitialMode
            window.styleMask.insert([.titled, .fullSizeContentView])
            window.hasShadow = true
            window.isMovableByWindowBackground = choosing
            window.titlebarAppearsTransparent = true
            // One shared native mask covers both the resize backing and live host.
            // Transparent chooser windows otherwise retain square bottom corners.
            if let frameView = window.contentView?.superview {
                frameView.wantsLayer = true
                frameView.layer?.cornerRadius = choosing ? Self.panelCornerRadius : 0
                frameView.layer?.masksToBounds = choosing
            }
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] where choosing {
                window.standardWindowButton(button)?.isHidden = true
            }
            if choosing {
                window.styleMask.remove(.resizable)
                window.collectionBehavior.remove(.fullScreenPrimary)
                window.collectionBehavior.insert(.fullScreenNone)
            } else {
                window.styleMask.insert(.resizable)
                window.collectionBehavior.remove(.fullScreenNone)
                window.collectionBehavior.insert(.fullScreenPrimary)
            }
            let old = ProjectWindowMorph.transitionOrigin ?? window.frame
            window.contentMinSize = .zero
            window.contentMaxSize = NSSize(width: 10000, height: 10000)
            let size = activating ? NSSize(width: 476, height: 486) : creating ? NSSize(width: 850, height: 720)
                : choosing ? NSSize(width: 520, height: 650) : NSSize(width: 1280, height: 820)
            var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
            // SwiftUI reserves the hidden title-bar safe area around fixed content.
            // Include it in the animated destination, not in a second resize at rest.
            if choosing { frame.size.height += max(0, window.frame.height - window.contentLayoutRect.height) }
            if preparing, let launcher = ProjectWindowMorph.launcherFrame { frame.size = launcher.size }
            let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? old
            let center = initial ? NSPoint(x: visible.midX, y: visible.midY) : NSPoint(x: old.midX, y: old.midY)
            let target = NSRect(x: center.x - frame.width / 2, y: center.y - frame.height / 2, width: frame.width, height: frame.height)
            let destination = mode == 1
                ? ProjectWindowMorph.starterDestination(in: window, size: frame.size)
                : !choosing ? (window.screen ?? NSScreen.main)?.visibleFrame ?? target : target
            let surface = NSColor(red: 250.0 / 255, green: 248.0 / 255, blue: 240.0 / 255, alpha: 1)
            let workspaceSurface = surface
            // Keep a visible window surface while its content is exchanged. Otherwise
            // the clear setup window becomes an invisible expanding frame on cancel.
            if !initial {
                window.isOpaque = false
                window.backgroundColor = .clear
            }
            ProjectWindowMorph.sizing.presentationSize = initial ? nil : (choosing ? size : destination.size)
            let lockSize = {
                // SwiftUI updates scene resizability while mounting the new host.
                // Apply the final native policy after that layout has settled.
                for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                    window.standardWindowButton(button)?.isHidden = choosing
                }
                if activating { window.standardWindowButton(.closeButton)?.isHidden = false }
                window.isOpaque = !choosing
                window.backgroundColor = choosing ? .clear : workspaceSurface
                // Match the actual destination content rect, including the hidden
                // titlebar allowance, so locking cannot clamp the final frame.
                let lockedContent = window.contentRect(forFrameRect: destination).size
                window.contentMinSize = choosing ? lockedContent : NSSize(width: 1180, height: 740)
                window.contentMaxSize = choosing ? lockedContent : NSSize(width: 10000, height: 10000)
                ProjectWindowMorph.sizing.fixedSize = choosing ? size : nil
            }
            if let restored = ProjectWindowMorph.returnFrame, !creating {
                ProjectWindowMorph.returnFrame = nil
                ProjectWindowMorph.openWorkspace(window: window, destination: restored, completion: lockSize)
            } else if creating && ProjectWindowMorph.pending {
                ProjectWindowMorph.expand(window: window, destination: destination, completion: lockSize)
            } else if !initial {
                ProjectWindowMorph.openWorkspace(window: window, destination: destination, completion: lockSize)
            } else {
                window.setFrame(destination, display: true)
                ProjectWindowMorph.clearCover(in: window)
                lockSize()
            }
        }
    }
}

/// One native window resizes consistently between the starter, setup and workspace.
@MainActor enum ProjectWindowMorph {
    static let sizing = WorkspaceWindowSizing()
    static var isTransitioning: Bool { sizing.isTransitioning || workspacePending }
    static var capsule: NSRect?
    static weak var anchor: NSView?
    static weak var sourceWindow: NSWindow?
    static var launcherFrame: NSRect?
    static var returnFrame: NSRect?
    private static var setupReturnFrame: NSRect?
    static var transitionOrigin: NSRect?
    static var pending = false
    static var workspacePending = false
    private static weak var modeWindow: NSWindow?
    private static var currentMode: Int?
    private(set) static var isInitialMode = true

    static func enter(mode: Int, window: NSWindow) -> Bool {
        if modeWindow !== window { currentMode = nil; modeWindow = window }
        guard currentMode != mode else { return false }
        isInitialMode = currentMode == nil
        currentMode = mode
        sourceWindow = window
        return true
    }

    private static var transitionID = UUID()
    private static var backingSurface: NSVisualEffectView?
    private static var surfaceTint: NSView?
    #if DEBUG
    private static var debugSamples = 0
    #endif

    /// The live SwiftUI content is laid out at its destination size, then clipped
    /// by the native window during its resize. Never turn vibrancy into a bitmap.
    private static func capture() {
        transitionID = UUID()
        if let window = sourceWindow ?? NSApp.keyWindow {
            // Keep the old content proposal until AppKit starts the resize. The new
            // SwiftUI sidebar and feed must not grow the frame during this handoff.
            sizing.presentationSize = window.contentLayoutRect.size
            // Establish the continuous surface before hiding content, including
            // transitions that start from the translucent launcher.
            window.isOpaque = false
            window.backgroundColor = .clear
            if let content = window.contentView, let parent = content.superview {
                backingSurface?.removeFromSuperview()
                let surface = NSVisualEffectView(frame: content.frame)
                surface.material = .hudWindow
                surface.blendingMode = .behindWindow
                surface.state = .active
                let tint = NSView(frame: surface.bounds)
                tint.wantsLayer = true
                tint.layer?.backgroundColor = NSColor(red: 250.0/255, green: 248.0/255, blue: 240.0/255, alpha: 1).cgColor
                tint.autoresizingMask = [.width, .height]
                tint.alphaValue = translucentDestination ? 0 : 1
                surface.addSubview(tint)
                surfaceTint = tint
                surface.autoresizingMask = [.width, .height]
                parent.addSubview(surface, positioned: .below, relativeTo: content)
                backingSurface = surface
                content.alphaValue = 0
            }
        }
        sizing.fixedSize = nil
        sizing.isTransitioning = true
    }
    static func clearCover(in window: NSWindow) {
        transitionID = UUID()
        window.contentView?.alphaValue = 1
        backingSurface?.removeFromSuperview(); backingSurface = nil; surfaceTint = nil
        sizing.presentationSize = nil
        sizing.isTransitioning = false
    }
    static var hasCover: Bool { false }
    private static func mainWindow() -> NSWindow? {
        // A project-switcher popover can be key; it must never supply our frame.
        if let sourceWindow, sourceWindow.isVisible { return sourceWindow }
        return NSApp.windows.first { $0.title == "Outloud" && $0.contentView != nil }
            ?? NSApp.mainWindow
    }
    static func begin(fromStarter: Bool = true) {
        sourceWindow = mainWindow()
        transitionOrigin = sourceWindow?.frame
        setupReturnFrame = transitionOrigin
        returnFrame = nil
        if fromStarter { launcherFrame = transitionOrigin }
        capture()
        pending = true
    }
    static func prepareWorkspace() {
        sourceWindow = mainWindow()
        transitionOrigin = sourceWindow?.frame
        if let frame = transitionOrigin, currentMode == 1 { launcherFrame = frame }
        setupReturnFrame = nil
        returnFrame = nil
        capture()
        workspacePending = true
    }
    static func preparePreparation() {
        sourceWindow = mainWindow()
        transitionOrigin = sourceWindow?.frame
        returnFrame = nil
        capture()
    }

    private static var translucentDestination: Bool {
        (currentMode == 1 || currentMode == 3 || currentMode == 4) && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }
    static func prepareReturn() {
        sourceWindow = mainWindow()
        transitionOrigin = sourceWindow?.frame
        capture()
    }
    static func starterDestination(in window: NSWindow, size: NSSize) -> NSRect {
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        var frame = launcherFrame ?? NSRect(x: screen.midX - size.width / 2,
                                            y: screen.midY - size.height / 2,
                                            width: size.width, height: size.height)
        frame.origin.x = min(max(frame.minX, screen.minX), screen.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, screen.minY), screen.maxY - frame.height)
        return frame
    }
    static func expand(window: NSWindow, destination: NSRect, completion: @escaping () -> Void) {
        pending = false
        grow(window: window, from: transitionOrigin ?? window.frame, to: destination, completion: completion)
    }
    static func resize(window: NSWindow, destination: NSRect, completion: @escaping () -> Void) {
        grow(window: window, from: transitionOrigin ?? window.frame, to: destination, completion: completion)
    }
    static func openWorkspace(window: NSWindow, destination: NSRect, completion: @escaping () -> Void) {
        workspacePending = false
        grow(window: window, from: transitionOrigin ?? window.frame, to: destination, completion: completion)
    }
    private static func grow(window: NSWindow, from: NSRect, to: NSRect, completion: @escaping () -> Void) {
        sourceWindow = window; transitionOrigin = nil
        let id = UUID(); transitionID = id
        sizing.isTransitioning = true
        let content = window.contentView
        if let content, let parent = content.superview, let surface = backingSurface {
            if surface.superview !== parent { surface.removeFromSuperview(); parent.addSubview(surface, positioned: .below, relativeTo: content) }
            surface.frame = content.frame
        }
        content?.alphaValue = 0
        content?.layoutSubtreeIfNeeded()
        let finish = {
            guard transitionID == id else { return }
            completion()
            // Both native limits and material are already at their destination.
            // Crossfade the live content with the same material, without a late
            // opaque-to-vibrant background switch.
            sizing.presentationSize = nil
            window.contentView?.layoutSubtreeIfNeeded()
            #if DEBUG
            if ProcessInfo.processInfo.environment["OUTLOUD_PREVIEW_MOTION_CHECK"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    guard transitionID == id else { return }
                    precondition(backingSurface?.alphaValue == 1, "Backing must fully cover the reveal; complementary alpha fades expose the desktop")
                    if !translucentDestination { precondition(surfaceTint?.alphaValue == 1, "Setup/workspace reveal must retain an opaque backdrop") }
                    fputs("Reveal coverage verified: backing=1 destination=\(currentMode ?? -1)\n", stderr)
                }
            }
            #endif
            NSAnimationContext.runAnimationGroup { context in
                context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                window.contentView?.animator().alphaValue = 1
                // Keep full backing coverage until the incoming host is opaque.
                // Simultaneous alpha fades expose the desktop at their midpoint.
            } completionHandler: {
                Task { @MainActor in
                    guard transitionID == id else { return }
                    window.contentView?.alphaValue = 1
                    #if DEBUG
                    if ProcessInfo.processInfo.environment["OUTLOUD_PREVIEW_MOTION_CHECK"] == "1" {
                        precondition(abs(window.frame.width - to.width) < 1 && abs(window.frame.height - to.height) < 1,
                                     "Final sizing constraints must not snap the animated destination")
                    }
                    #endif
                    backingSurface?.removeFromSuperview(); backingSurface = nil; surfaceTint = nil
                    sizing.isTransitioning = false
                }
            }
        }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            window.setFrame(to, display: true); finish(); return
        }
        if window.frame != from { window.setFrame(from, display: true) }
        // Blend the destination material during motion, never as a final colour swap.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.48
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            surfaceTint?.animator().alphaValue = translucentDestination ? 0 : 1
        }
        #if DEBUG
        if ProcessInfo.processInfo.environment["OUTLOUD_PREVIEW_MOTION_CHECK"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                guard transitionID == id, let live = window.contentView else { return }
                precondition(sizing.presentationSize != nil, "Incoming content must keep a stable layout during resize")
                precondition(live.alphaValue == 0, "Text must stay hidden until its destination frame is ready")
                precondition(backingSurface?.superview != nil && backingSurface?.alphaValue == 1, "Resize must keep its native backing surface when SwiftUI changes window material")
                precondition((backingSurface?.bounds.width ?? 0) >= live.bounds.width - 1, "Backing surface must fill the resizing window")
                fputs("Live motion sample: frame=\(window.frame) layout=\(sizing.presentationSize!) alpha=\(live.alphaValue) bitmap=none\n", stderr)
                if let bitmap = live.bitmapImageRepForCachingDisplay(in: live.bounds) {
                    live.cacheDisplay(in: live.bounds, to: bitmap)
                    debugSamples += 1
                    if let sample = Int(ProcessInfo.processInfo.environment["OUTLOUD_PREVIEW_MID_FRAME"] ?? ""), sample == debugSamples,
                       let data = bitmap.representation(using: .png, properties: [:]) {
                        // Export the visible app surface, respecting the host's
                        // opacity; cacheDisplay alone ignores NSView.alphaValue.
                        let image = NSImage(data: data)!
                        let visible = NSImage(size: live.bounds.size)
                        visible.lockFocus()
                        window.backgroundColor.setFill(); live.bounds.fill()
                        image.draw(in: live.bounds, from: .zero, operation: .sourceOver, fraction: live.alphaValue)
                        visible.unlockFocus()
                        if let tiff = visible.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) { FileHandle.standardOutput.write(png) }
                        NSApp.terminate(nil)
                    }
                }
            }
        }
        #endif
        // Let SwiftUI finish installing the destination host and releasing its
        // old content-size constraints before starting the first AppKit frame.
        DispatchQueue.main.async {
            guard transitionID == id else { return }
            window.contentView?.layoutSubtreeIfNeeded()
            window.contentMinSize = .zero
            window.contentMaxSize = NSSize(width: 10000, height: 10000)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.68
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0, 0.2, 1)
                window.animator().setFrame(to, display: true)
            } completionHandler: { Task { @MainActor in finish() } }
        }
    }
    static func collapse(completion: @escaping () -> Void) {
        prepareReturn()
        returnFrame = setupReturnFrame
        setupReturnFrame = nil
        // Change the view once; WorkspaceWindowMode owns the single resize animation.
        completion()
    }
}
