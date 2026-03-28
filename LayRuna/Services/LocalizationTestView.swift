//
//  LocalizationTestView.swift
//  LayRuna
//
//  TEMPORARY FILE - Use to validate localization is working
//  Delete this file after testing
//

import SwiftUI

struct LocalizationTestView: View {
    @StateObject private var localization = LocalizationService.shared
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    
                    // Coverage Report
                    Section {
                        Text("Coverage Report")
                            .font(.title2)
                            .fontWeight(.bold)
                        
                        let coverage = localization.validateCoverage()
                        ForEach(coverage.sorted(by: { $0.key < $1.key }), id: \.key) { lang, count in
                            HStack {
                                Text(lang.uppercased())
                                    .fontWeight(.medium)
                                    .frame(width: 40, alignment: .leading)
                                Text("\(count) strings")
                                    .foregroundColor(.secondary)
                                Spacer()
                                if count >= 483 {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.green)
                                } else if count >= 99 {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundColor(.orange)
                                } else {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.red)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .padding()
                    .background(Color(.systemGray6))
                    .cornerRadius(12)
                    
                    // Test Sample Strings
                    Section {
                        Text("Test Sample Strings")
                            .font(.title2)
                            .fontWeight(.bold)
                        
                        VStack(alignment: .leading, spacing: 12) {
                            TestStringRow(key: "brand.tagline", value: "brand.tagline".localized)
                            TestStringRow(key: "onboarding.continue", value: "onboarding.continue".localized)
                            TestStringRow(key: "tabs.home", value: "tabs.home".localized)
                            TestStringRow(key: "assessment.continue", value: "assessment.continue".localized)
                            TestStringRow(key: "study.hub", value: "study.hub".localized)
                            TestStringRow(key: "cafe.title", value: "cafe.title".localized)
                        }
                    }
                    .padding()
                    .background(Color(.systemGray6))
                    .cornerRadius(12)
                    
                    // Language Switcher
                    Section {
                        Text("Test Language Switching")
                            .font(.title2)
                            .fontWeight(.bold)
                        
                        HStack(spacing: 12) {
                            LanguageButton(code: "en", name: "EN")
                            LanguageButton(code: "es", name: "ES")
                            LanguageButton(code: "ca", name: "CA")
                        }
                    }
                    .padding()
                    .background(Color(.systemGray6))
                    .cornerRadius(12)
                    
                }
                .padding()
            }
            .navigationTitle("Localization Test")
        }
    }
}

struct TestStringRow: View {
    let key: String
    let value: String
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(key)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(value)
                .font(.body)
            
            // Validation
            if value == key {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.red)
                    Text("Missing translation!")
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct LanguageButton: View {
    let code: String
    let name: String
    @StateObject private var localization = LocalizationService.shared
    
    var body: some View {
        Button(action: {
            localization.setLanguage(code)
        }) {
            Text(name)
                .fontWeight(.semibold)
                .foregroundColor(localization.currentLanguage == code ? .white : .primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(localization.currentLanguage == code ? Color.blue : Color(.systemGray5))
                .cornerRadius(8)
        }
    }
}

// MARK: - Preview

struct LocalizationTestView_Previews: PreviewProvider {
    static var previews: some View {
        LocalizationTestView()
    }
}
