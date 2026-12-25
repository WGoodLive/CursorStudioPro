import Foundation
import ServiceManagement

enum LaunchAtLoginError: LocalizedError {
    case notRunningFromAppBundle

    var errorDescription: String? {
        switch self {
        case .notRunningFromAppBundle:
            return "请先打包并从 CursorStudioPro.app（推荐放在「应用程序」文件夹）启动后再开启开机自启"
        }
    }
}

@MainActor
final class LaunchAtLoginService {
    var isRunningFromAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension.lowercased() == "app"
    }

    var status: SMAppService.Status {
        guard isRunningFromAppBundle else { return .notRegistered }
        return SMAppService.mainApp.status
    }

    var isEnabled: Bool {
        status == .enabled
    }

    var requiresApproval: Bool {
        status == .requiresApproval
    }

    func setEnabled(_ enabled: Bool) throws {
        guard isRunningFromAppBundle else {
            throw LaunchAtLoginError.notRunningFromAppBundle
        }
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else {
            if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
        }
    }

    func openSystemLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
