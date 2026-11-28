import Foundation

public enum LoginItemState: Sendable, Equatable {
    case checking, enabled, approvalNeeded, notRegistered, unavailable, unknown
    public var label: String {
        switch self {
        case .checking: return "Checking…"
        case .enabled: return "Enabled"
        case .approvalNeeded: return "Approval needed"
        case .notRegistered: return "Off"
        case .unavailable: return "Unavailable"
        case .unknown: return "Unknown"
        }
    }
    public var isRegistered: Bool { self == .enabled || self == .approvalNeeded }
    public var canRequest: Bool { self != .checking && self != .unavailable && self != .unknown }
    public var explanation: String {
        switch self {
        case .checking: return "Checking this app's login-item registration."
        case .enabled: return "AI Switch is registered and allowed to start at login."
        case .approvalNeeded: return "Registration exists, but macOS approval is needed or was revoked. Review Login Items in System Settings."
        case .notRegistered: return "AI Switch is not registered to start at login."
        case .unavailable: return "macOS cannot find an eligible service for this installation. Reopen an installed copy of the packaged app and review Login Items."
        case .unknown: return "The login-item state is not recognized. Review it in System Settings."
        }
    }
}

public enum NotificationPermission: Sendable, Equatable {
    case checking, notRequested, allowed, denied, quiet, temporary, unknown
    public var label: String {
        switch self {
        case .checking: return "Checking…"
        case .notRequested: return "Not requested"
        case .allowed: return "Allowed"
        case .denied: return "Blocked in System Settings"
        case .quiet: return "Quiet delivery"
        case .temporary: return "Temporary authorization"
        case .unknown: return "Unknown"
        }
    }
    public var canDeliver: Bool { [.allowed, .quiet, .temporary].contains(self) }
    /// What Settings shows. A reading is attributed to macOS rather than stated as fact: macOS 27.2.1 reported
    /// authorized and enabled while System Settings showed Allow notifications turned off.
    public func status(deliveryEnabled: Bool) -> String {
        switch self {
        case .checking, .unknown: return label
        default: return "macOS reports: " + label + (canDeliver && !deliveryEnabled ? "; delivery is disabled" : "")
        }
    }
}
