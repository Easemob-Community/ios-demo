import Foundation
import HyphenateChat

enum ChatType {
    case single
    case group

    var sdkType: EMChatType {
        switch self {
        case .single: return .chat
        case .group: return .groupChat
        }
    }
}

struct ChatServiceError: LocalizedError {
    let code: Int
    let errorDescription: String?

    init(_ error: EMError) {
        code = error.code.rawValue
        errorDescription = error.errorDescription
    }
}

final class ChatService {
    static let shared = ChatService()

    private init() {}

    func login(userId: String, token: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            EMClient.shared().login(withUsername: userId, token: token) { _, error in
                if let error {
                    continuation.resume(throwing: ChatServiceError(error))
                } else {
                    continuation.resume()
                }
            }
        }
    }

    func logout() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            EMClient.shared().logout(true) { error in
                if let error {
                    continuation.resume(throwing: ChatServiceError(error))
                } else {
                    continuation.resume()
                }
            }
        }
    }

    func sendText(_ content: String, to targetId: String, chatType: ChatType) async throws -> EMChatMessage {
        let body = EMTextMessageBody(text: content)
        let message = EMChatMessage(
            conversationID: targetId,
            from: EMClient.shared().currentUsername ?? "",
            to: targetId,
            body: body,
            ext: nil
        )
        message.chatType = chatType.sdkType

        return try await withCheckedThrowingContinuation { continuation in
            EMClient.shared().chatManager?.send(message, progress: nil) { sent, error in
                if let error {
                    continuation.resume(throwing: ChatServiceError(error))
                } else {
                    continuation.resume(returning: sent ?? message)
                }
            }
        }
    }
}
