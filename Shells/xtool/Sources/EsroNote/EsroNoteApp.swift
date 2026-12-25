import InkApp
import SwiftUI

@main
struct EsroNoteApp: App {
    var body: some Scene {
        WindowGroup {
            // Sign in with Apple erst einschalten, wenn die Hülle mit dem
            // bezahlten Team signiert wird (siehe xtool.yml → entitlementsPath).
            RootView(options: RootOptions(appleSignInEnabled: false))
        }
    }
}
