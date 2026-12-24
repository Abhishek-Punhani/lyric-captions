import Foundation

/// Turns clock positions into a current line without flicker: a small backwards correction at a
/// line boundary must not show the previous line again, but a real seek back must.
public struct LyricCursor: Equatable, Sendable {
    public private(set) var index: Int?
    /// Larger than clock jitter, smaller than the shortest skip a player offers.
    static let seekThreshold = 0.4
    private var lastPosition = -Double.infinity

    public init() {}

    @discardableResult
    public mutating func advance(to position: Double, in sheet: LyricSheet) -> Int? {
        let jitter = position < lastPosition && lastPosition - position < Self.seekThreshold
        if !jitter {
            index = sheet.index(at: position)
            lastPosition = position
        }
        return index
    }
}
