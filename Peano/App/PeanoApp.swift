import SwiftUI

@main @MainActor struct PeanoApp:App {
    @State private var studio=Studio()
    @Environment(\.scenePhase) private var phase
    var body:some Scene {
        WindowGroup {
            Desk()
                .environment(studio)
                .tint(.jade)
                .preferredColorScheme(.light)
                .environment(\.locale,Locale(identifier:"zh_Hans_CN"))
                .onOpenURL {studio.importURL($0)}
                .onChange(of:phase){ _,new in
                    if new == .background {studio.background()}
                    if new == .active && studio.source == .midi {studio.midi.refresh()}
                }
        }
    }
}
