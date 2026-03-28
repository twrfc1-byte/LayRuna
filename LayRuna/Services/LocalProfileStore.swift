//
//  LocalProfileStore.swift
//  LayRuna
//
//  Single place for profile-related UserDefaults: language, placement, onboarding.
//

import Foundation

enum LocalProfileStore {
    private static let defaults = UserDefaults.standard
    
    // MARK: - Base language
    static var baseLanguageName: String? {
        get { defaults.string(forKey: "baseLanguageName") }
        set { defaults.set(newValue, forKey: "baseLanguageName") }
    }
    static var baseLanguageCode: String? {
        get { defaults.string(forKey: "baseLanguageCode") }
        set { defaults.set(newValue, forKey: "baseLanguageCode") }
    }
    static var baseLanguageDbCode: String? {
        get { defaults.string(forKey: "baseLanguageDbCode") }
        set { defaults.set(newValue, forKey: "baseLanguageDbCode") }
    }
    
    // MARK: - Target language
    static var targetLanguageName: String? {
        get { defaults.string(forKey: "targetLanguageName") }
        set { defaults.set(newValue, forKey: "targetLanguageName") }
    }
    static var targetLanguageCode: String? {
        get { defaults.string(forKey: "targetLanguageCode") }
        set { defaults.set(newValue, forKey: "targetLanguageCode") }
    }
    static var targetLanguageDbCode: String? {
        get { defaults.string(forKey: "targetLanguageDbCode") }
        set { defaults.set(newValue, forKey: "targetLanguageDbCode") }
    }
    
    // MARK: - Placement & onboarding
    static var placementLevelCode: String? {
        get { defaults.string(forKey: "placementLevelCode") }
        set { defaults.set(newValue, forKey: "placementLevelCode") }
    }
    static var hasCompletedPlacement: Bool {
        get { defaults.bool(forKey: "hasCompletedPlacement") }
        set { defaults.set(newValue, forKey: "hasCompletedPlacement") }
    }
    static var onboardingComplete: Bool {
        get { defaults.bool(forKey: "onboardingComplete") }
        set { defaults.set(newValue, forKey: "onboardingComplete") }
    }
}
