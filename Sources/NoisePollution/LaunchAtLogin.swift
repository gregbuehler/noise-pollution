import Foundation
import ServiceManagement
import os

/// Thin wrapper over `SMAppService.mainApp`.
///
/// Registration only works from a signed bundle. An ad-hoc signature (what the
/// Makefile applies) is enough, but launchservices keys off the bundle path, so
/// registering a copy in `build/` and then moving it can leave a stale entry —
/// hence `install` re-registers nothing and we surface status live.
enum LaunchAtLogin {
    private static let logger = Logger(subsystem: "dev.gbuehler.NoisePollution", category: "login")

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// True when the user has to finish the job in System Settings.
    static var requiresApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    /// - Returns: nil on success, otherwise a user-presentable message.
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> String? {
        do {
            if enabled {
                guard SMAppService.mainApp.status != .enabled else { return nil }
                try SMAppService.mainApp.register()
            } else {
                guard SMAppService.mainApp.status == .enabled else { return nil }
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            logger.error("login item update failed: \(error.localizedDescription, privacy: .public)")
            if requiresApproval {
                return "Approve Noise Pollution in System Settings › General › Login Items."
            }
            return "Couldn't update login item: \(error.localizedDescription)"
        }
    }

    static func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
