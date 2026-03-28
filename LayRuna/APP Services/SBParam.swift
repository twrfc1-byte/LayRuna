// SBParam.swift
import Foundation
import Combine

/// Minimal property wrapper placeholder to avoid 'enclosingInstance' static subscript issues.
@propertyWrapper
struct SBParam<Value> {
    var wrappedValue: Value
    init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
}
