import SwiftUI
import AppKit
import MacRARCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        setupDockIcon()
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            for window in sender.windows {
                window.makeKeyAndOrderFront(self)
            }
        }
        sender.activate(ignoringOtherApps: true)
        return true
    }

    private func setupDockIcon() {
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") ??
                         Bundle.main.url(forResource: "AppIcon", withExtension: "png"),
           let image = NSImage(contentsOf: iconURL) {
            NSApplication.shared.applicationIconImage = image
            NSApplication.shared.dockTile.display()
            return
        }

        let bundleURL = Bundle.main.bundleURL
        var candidateURLs: [URL] = [
            bundleURL.appendingPathComponent("Contents/Resources/AppIcon.icns"),
            bundleURL.appendingPathComponent("Contents/Resources/AppIcon.png"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/AppIcon.icns"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/AppIcon.png")
        ]
        if let resourceURL = Bundle.main.resourceURL {
            candidateURLs.append(resourceURL.appendingPathComponent("AppIcon.icns"))
            candidateURLs.append(resourceURL.appendingPathComponent("AppIcon.png"))
        }

        for url in candidateURLs {
            if let image = NSImage(contentsOf: url) {
                NSApplication.shared.applicationIconImage = image
                NSApplication.shared.dockTile.display()
                break
            }
        }
    }
}

@main
struct MacRARApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup {
            MainView(state: state)
                .preferredColorScheme(state.isDarkMode ? .dark : .light)
                .frame(minWidth: 700, idealWidth: 850, minHeight: 500, idealHeight: 620)
                .onAppear {
                    state.applyCurrentTheme()
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
    }
}
