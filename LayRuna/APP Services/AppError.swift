import Foundation
import Combine

enum AppError: LocalizedError, Identifiable {
    case network(String)
    case backend(String)
    case unknown(String)

    var id: String {
        switch self {
        case .network(let message),
             .backend(let message),
             .unknown(let message):
            return message
        }
    }

    var errorDescription: String? {
        switch self {
        case .network(let message),
             .backend(let message),
             .unknown(let message):
            return message
        }
    }
}
