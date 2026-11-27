import AppKit
import SwiftUI

/// NSHostingView that accepts the first click in an inactive window. Without
/// this, the first click on +/− in Settings only activates the window, and the
/// first click on the floating player controls can be swallowed.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}
