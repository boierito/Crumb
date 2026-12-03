# Crumb: three-tab navigation preview

This is a standalone SwiftUI app compiled for iOS Simulator with an iOS 16.4 deployment target. It reuses Crumb's visual components from ContentView.swift, but has no service access, account credentials, real files or production download logic.

Without a scene argument, the mock state advances automatically. Tap a result for its app page, select a version, and enqueue it. The task advances in Activity, then generates a sample entry in Library → Files. Favorites and preferences work within the session. Settings are accessed via the account icon. The app runs state assertions on launch before presenting its screenshot scenarios.
