import SwiftUI

@main
struct FitnessAppApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .onAppear {
                    model.runAutoBackup()
                }
        }
    }
}
