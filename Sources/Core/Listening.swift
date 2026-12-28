import Foundation

/// What pressing real keys does to the picked controls while the app listens for them.
extension DeviceDrawing {
    /// The control that reports this key.
    public func control(for key: KeyID) -> Control? { controls.first { $0.key == key } ?? controls.first { $0.also.contains(key) } }

    /// A press picks its control alone. Pressed while others are held, it joins what is picked.
    public func picked(_ current: Set<String>, pressing key: KeyID, held: Set<KeyID>) -> Set<String> {
        guard let control = control(for: key) else { return current }
        let others = held.compactMap { self.control(for: $0)?.id }.filter { $0 != control.id }
        return others.isEmpty ? [control.id] : current.union([control.id])
    }
}

/// Decides which key events macOS doesn't get while the app listens.
/// A key that was already down when listening began still gets its release, or macOS would think it is stuck.
public struct SilencedKeys: Sendable {
    public enum Event: Sendable { case down, up, modifier }
    private var downBefore: Set<Int>
    public init(downBefore: Set<Int> = []) { self.downBefore = downBefore }

    public mutating func swallows(_ code: Int, _ event: Event) -> Bool {
        // The first change of a modifier that was down is its release.
        event == .down || downBefore.remove(code) == nil
    }
}
