import SwiftUI

/// Prolonge l'écran de lancement du système (Info.plist, image `LaunchLogo`) :
/// l'aiguille monte jusqu'à sa position du logo, puis l'app apparaît.
struct LaunchOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle = -162.0
    @State private var isVisible = true

    var body: some View {
        ZStack {
            if isVisible {
                ZStack {
                    Color("LaunchBackground")
                    Image("LaunchDial")
                    // Le pivot de l'aiguille est un peu sous le centre de l'image.
                    Image("LaunchNeedle").rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: 415.0 / 680))
                }
                .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            // Laisse finir le fondu du système, puis enchaîne sur la fin réelle du mouvement :
            // un démarrage lent ne coupe pas l'aiguille.
            try? await Task.sleep(for: .seconds(0.2))
            guard !reduceMotion else { return hide() }
            withAnimation(.spring(duration: 0.65, bounce: 0.2), completionCriteria: .logicallyComplete) { angle = 0 } completion: { hide() }
        }
    }

    private func hide() {
        withAnimation(.easeOut(duration: 0.25)) { isVisible = false }
    }
}
