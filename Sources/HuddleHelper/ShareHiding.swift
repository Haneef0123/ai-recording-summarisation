import AppKit

/// The panel hides itself from screen share, but its popovers and hover hints are windows of their own,
/// so every window the app opens follows the same switch. The menu bar item and its menu are left alone.
enum ShareHiding {
    static func apply(_ window: NSWindow, hide: Bool, panel: NSWindow?) {
        let name = window.className
        guard window !== panel, !name.contains("StatusBar"), !name.contains("Menu") else { return }
        let type: NSWindow.SharingType = hide ? .none : .readOnly
        if window.sharingType != type { window.sharingType = type }
    }
}
