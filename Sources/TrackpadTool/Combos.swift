import AppKit

/// A combo (saved or shared setup) is made of parts. You choose which parts
/// go into an exported combo, and which parts of a combo to use.
enum ComboPart: String, CaseIterable, Identifiable, Codable {
    case threeFingers, fourFingers, tipTap, edgeSwipes, cornerClicks, forcePress, perApp, shortcuts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .threeFingers: return "Three fingers"
        case .fourFingers: return "Four fingers"
        case .tipTap: return "TipTap"
        case .edgeSwipes: return "Edge swipes"
        case .cornerClicks: return "Corner clicks"
        case .forcePress: return "Force press"
        case .perApp: return "Per-app setups"
        case .shortcuts: return "Keyboard shortcuts"
        }
    }

    var symbol: String {
        switch self {
        case .threeFingers: return "3.square"
        case .fourFingers: return "4.square"
        case .tipTap: return "hand.tap"
        case .edgeSwipes: return "rectangle.portrait.and.arrow.right"
        case .cornerClicks: return "square.dashed"
        case .forcePress: return "hand.point.up.braille"
        case .perApp: return "app.badge"
        case .shortcuts: return "command"
        }
    }

    /// The gestures this part holds (the per-app part holds its own copies
    /// of any gesture).
    var group: GestureGroup? {
        switch self {
        case .threeFingers: return .threeFingers
        case .fourFingers: return .fourFingers
        case .tipTap: return .tipTap
        case .edgeSwipes: return .edgeSwipes
        case .cornerClicks: return .cornerClicks
        case .forcePress: return .forcePress
        case .perApp, .shortcuts: return nil
        }
    }

    var gestures: [Gesture] { group?.gestures ?? [] }

    /// The module that makes this kind of gesture or setup work.
    var module: ModuleID? {
        switch self {
        case .perApp: return .perAppGestures
        case .shortcuts: return nil
        default: return group?.module
        }
    }

}
