//
//  AI_ResetApp.swift
//  AI Reset
//
//  Created by Samuel Snow on 11/29/26.
//

import SwiftUI
import UserNotifications

@main
struct AI_ResetApp: App {
    @State private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase
    private let notificationDelegate = NotificationDelegate()

    init() {
        UNUserNotificationCenter.current().delegate = notificationDelegate
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .tint(Theme.ink)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.refresh() }
        }
    }
}
