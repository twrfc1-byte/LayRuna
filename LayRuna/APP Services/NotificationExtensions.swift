import Foundation

extension Notification.Name {
    /// Posted when decks are added, removed, or updated
    static let decksDidChange = Notification.Name("decksDidChange")
    
    // MARK: - Tab Navigation
    
    /// Posted when user taps "View All" to switch to Decks tab
    static let switchToDecksTab = Notification.Name("switchToDecksTab")
    
    /// Posted to open a curriculum layer in Decks (`userInfo`: `layerCode` String).
    static let openCurriculumLayerInDecks = Notification.Name("openCurriculumLayerInDecks")
    
    /// Posted when user taps "Go to Study Hub" to switch to Study tab
    static let switchToStudyTab = Notification.Name("switchToStudyTab")
    
    /// Posted to switch to Café tab
    static let switchToCafeTab = Notification.Name("switchToCafeTab")
    
    /// Posted to switch to Home tab
    static let switchToHomeTab = Notification.Name("switchToHomeTab")
    
    /// Posted to switch to Profile tab
    static let switchToProfileTab = Notification.Name("switchToProfileTab")
}
