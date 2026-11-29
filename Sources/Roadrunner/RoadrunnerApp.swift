import AppKit
import SwiftUI

/// The app's entry point.
///
/// `@main` marks where the program starts. For a SwiftUI `App`, Swift
/// generates the `main()` that creates this struct and runs the app.
@main
struct RoadrunnerApp: App {
    /// Connects a small AppKit delegate, for the one lifecycle hook SwiftUI lacks.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    /// The model behind every view.
    ///
    /// `@State` makes SwiftUI create it once and keep it for the app's life.
    /// The `App` struct itself is rebuilt often; a plain `let` would make a
    /// new model each time.
    @State private var model = SpeedTestModel()

    /// The app's scenes: the main window and the Settings window.
    var body: some Scene {
        // `Window` (not `WindowGroup`) means exactly one main window; File ›
        // New Window wouldn't make sense for a speed test.
        Window("Roadrunner", id: "main") {
            ContentView(model: model)
        }
        // No title bar strip: the content's background runs up behind the
        // traffic-light buttons.
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 900, height: 760)
        // The window can grow but not shrink below the content's minimum size.
        .windowResizability(.contentMinSize)
        .commands {
            // Adds our items to the File menu, after "New".
            CommandGroup(after: .newItem) {
                Button("Run Speed Test") { model.start() }
                    .keyboardShortcut("r")
                    .disabled(model.isRunning)
                Button("Stop Test") { model.cancel() }
                    .keyboardShortcut(".")
                    .disabled(!model.isRunning)
            }
        }

        // `Settings` adds Roadrunner › Settings… (⌘,) and its window.
        Settings {
            SettingsView(model: model)
        }
    }
}

/// Handles app lifecycle events SwiftUI doesn't expose.
///
/// A `class` that inherits from `NSObject`, because AppKit's delegate
/// protocols come from Objective-C and require it.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Quits when the main window closes, like most single-window utilities.
    ///
    /// - Parameter sender: The app.
    /// - Returns: `true` to quit.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
