import Foundation
import SceneKit
import Combine

/// Manages Ready Player Me avatar loading and caching
class ReadyPlayerMeManager: ObservableObject {
    
    static let shared = ReadyPlayerMeManager()
    
    // Your Ready Player Me App ID
    static let appId = "69455da7b6e875beee4060ba"
    
    // Cache directory for downloaded avatars
    private let cacheDirectory: URL
    
    @Published var isLoading = false
    @Published var loadError: String?
    
    private init() {
        let paths = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
        cacheDirectory = paths[0].appendingPathComponent("ReadyPlayerMe", isDirectory: true)
        
        // Create cache directory if needed
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }
    
    // MARK: - Avatar URLs
    
    /// Default tutor avatars - add more as needed
    struct TutorAvatars {
        static let primary = "69455dc7220569853fbc7d68"
        
        // You can add more avatar IDs here for different tutors
        // static let friendly = "AVATAR_ID_HERE"
        // static let professional = "AVATAR_ID_HERE"
    }
    
    /// Get the GLB download URL for an avatar
    func glbURL(for avatarId: String) -> URL? {
        // Add morphTargets and quality parameters for lip-sync support
        // textureAtlas 2048 + lod=0 = max packaged quality when downloading GLBs (café uses bundled tutors; this helps other flows).
        let urlString = "https://models.readyplayer.me/\(avatarId).glb?morphTargets=viseme_sil,viseme_PP,viseme_FF,viseme_TH,viseme_DD,viseme_kk,viseme_CH,viseme_SS,viseme_nn,viseme_RR,viseme_aa,viseme_E,viseme_I,viseme_O,viseme_U&textureAtlas=2048&lod=0"
        return URL(string: urlString)
    }
    
    /// Get the 2D render URL (fallback/thumbnail)
    func thumbnailURL(for avatarId: String) -> URL? {
        URL(string: "https://models.readyplayer.me/\(avatarId).png?scene=fullbody-portrait-v1&background=transparent")
    }
    
    // MARK: - Caching
    
    /// Local file path for cached avatar
    func cachedPath(for avatarId: String) -> URL {
        cacheDirectory.appendingPathComponent("\(avatarId).glb")
    }
    
    /// Check if avatar is already cached
    func isCached(avatarId: String) -> Bool {
        FileManager.default.fileExists(atPath: cachedPath(for: avatarId).path)
    }
    
    // MARK: - Download
    
    /// Download avatar GLB file and cache it
    func downloadAvatar(avatarId: String) async throws -> URL {
        let localPath = cachedPath(for: avatarId)
        
        // Return cached version if available
        if isCached(avatarId: avatarId) {
            print("✅ Using cached avatar: \(avatarId)")
            return localPath
        }
        
        guard let remoteURL = glbURL(for: avatarId) else {
            throw ReadyPlayerMeError.invalidURL
        }
        
        print("⬇️ Downloading avatar: \(avatarId)")
        
        await MainActor.run {
            isLoading = true
            loadError = nil
        }
        
        do {
            let (tempURL, response) = try await URLSession.shared.download(from: remoteURL)
            
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200 else {
                throw ReadyPlayerMeError.downloadFailed
            }
            
            // Move to cache
            if FileManager.default.fileExists(atPath: localPath.path) {
                try FileManager.default.removeItem(at: localPath)
            }
            try FileManager.default.moveItem(at: tempURL, to: localPath)
            
            print("✅ Avatar cached: \(avatarId)")
            
            await MainActor.run {
                isLoading = false
            }
            
            return localPath
            
        } catch {
            await MainActor.run {
                isLoading = false
                loadError = error.localizedDescription
            }
            throw error
        }
    }
    
    /// Clear all cached avatars
    func clearCache() {
        try? FileManager.default.removeItem(at: cacheDirectory)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }
}

// MARK: - Errors

enum ReadyPlayerMeError: LocalizedError {
    case invalidURL
    case downloadFailed
    case loadFailed
    case visemesNotSupported
    
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid avatar URL"
        case .downloadFailed:
            return "Failed to download avatar"
        case .loadFailed:
            return "Failed to load avatar model"
        case .visemesNotSupported:
            return "Avatar doesn't support lip-sync"
        }
    }
}
