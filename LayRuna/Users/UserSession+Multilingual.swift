// UserSession+Multilingual.swift
// LayRuna - UserSession Extensions for Multilingual Support

import SwiftUI

// MARK: - Multilingual Extension
extension UserSession {
    
    /// Get the database-compatible language code (ISO 639-1)
    /// Extracts "es" from "es-ES", "fr" from "fr-FR", etc.
    var databaseLanguageCode: String {
        return String(targetLanguageCode.prefix(2))
    }
}
