import CoreGraphics

/// How a device's drawing and its details share the room: the details below the drawing, or to its right in one column.
/// Whichever leaves the bigger drawing, so it suits any window and any shape of device.
public struct InfoLayout: Equatable, Sendable {
    public static let gap: CGFloat = 18
    /// The width of the details to the right of the drawing. They take what the drawing leaves, within these.
    public static let sideWidths: ClosedRange<CGFloat> = 320...460

    public let isBeside: Bool
    public let drawing: CGSize
    public let detailsWidth: CGFloat

    /// - Parameters:
    ///   - shape: The drawing's width divided by its height.
    ///   - leastDetails: The height the details keep when they are below. Only the rest is for the drawing.
    public init(room: CGSize, shape: CGFloat, leastDetails: CGFloat) {
        func largest(_ width: CGFloat, _ height: CGFloat) -> CGSize {
            let width = max(min(width, height * shape), 1)
            return CGSize(width: width, height: width / shape)
        }
        let below = largest(room.width, room.height - Self.gap - leastDetails)
        let beside = largest(room.width - Self.gap - Self.sideWidths.lowerBound, room.height)
        isBeside = beside.width > below.width
        drawing = isBeside ? beside : below
        detailsWidth = isBeside ? min(room.width - Self.gap - beside.width, Self.sideWidths.upperBound) : max(room.width, 1)
    }
}
