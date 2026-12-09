//
//  AiTerminalApp.swift
//  AiTerminal
//
//  Created by ByteDance on 2026/11/19.
//

#if os(macOS)
import AppKit

@main
@MainActor
enum AiTerminalApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = IslandController()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
#else
import SwiftUI

@main
struct AiTerminalApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
#endif
