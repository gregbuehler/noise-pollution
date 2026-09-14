import SwiftUI

@main
struct NoisePollutionApp: App {
    @State private var controller = NoiseController()

    var body: some Scene {
        MenuBarExtra {
            ControlPanelView(controller: controller)
        } label: {
            // Variable-value symbol: the waveform bars fill in proportion to
            // volume, so the menu bar itself acts as a level indicator.
            Image(systemName: controller.statusSymbol, variableValue: controller.statusSymbolValue)
        }
        // `.window` gives the popover panel rather than a classic NSMenu.
        .menuBarExtraStyle(.window)
    }
}
