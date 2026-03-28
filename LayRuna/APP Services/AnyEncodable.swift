import Foundation

/// Type-erased Encodable that is NOT actor-isolated.
/// Keep this file at top level (not nested) so it cannot inherit `@MainActor`.
public struct AnyEncodable: Encodable, @unchecked Sendable {
    private let encodeImpl: (Encoder) throws -> Void
    public init<T: Encodable>(_ value: T) { self.encodeImpl = value.encode }
    public func encode(to encoder: Encoder) throws { try encodeImpl(encoder) }
}
