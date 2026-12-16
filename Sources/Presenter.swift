import AppKit

/// Shows our Touch Bar over another app, with the Control Strip left in place.
/// NSTouchBar can do this, but Apple keeps it private, so each call is made by name and only
/// after asking whether this macOS still has it.
enum Presenter {
    private static let showing = NSSelectorFromString("presentSystemModalTouchBar:systemTrayItemIdentifier:")
    private static let hiding = NSSelectorFromString("dismissSystemModalTouchBar:")

    static var isAvailable: Bool { [showing, hiding].allSatisfy(NSTouchBar.responds(to:)) }

    static func present(_ bar: NSTouchBar) {
        if isAvailable { _ = NSTouchBar.perform(showing, with: bar, with: nil) }
    }

    static func dismiss(_ bar: NSTouchBar) {
        if isAvailable { _ = NSTouchBar.perform(hiding, with: bar) }
    }
}
