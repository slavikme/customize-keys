/// Whether someone who has signed in is at the Mac. Keys are read straight from the hardware,
/// so they still arrive while the screen is locked.
public enum SessionState: Sendable {
    case active, locked
    /// Another user is signed in at the screen.
    case away

    /// While the Mac is locked, only media controls work, as they do on any keyboard.
    public func allows(_ action: KeyAction) -> Bool {
        switch self {
        case .active: true
        case .locked: action.flattened.allSatisfy { if case .media = $0 { true } else { false } }
        case .away: false
        }
    }
}
