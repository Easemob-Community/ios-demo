#import "ChatService.h"

@implementation ChatService

+ (instancetype)shared {
    static ChatService *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ instance = [[self alloc] init]; });
    return instance;
}

- (void)loginWithUserId:(NSString *)userId
                  token:(NSString *)token
             completion:(void(^)(NSError * _Nullable error))completion {
    [[EMClient sharedClient] loginWithUsername:userId
                                        token:token
                                   completion:^(NSString *aUsername, EMError *aError) {
        if (completion) completion(aError ? [NSError errorWithDomain:@"EMError"
                                                                code:aError.code
                                                            userInfo:@{NSLocalizedDescriptionKey: aError.errorDescription}] : nil);
    }];
}

- (void)logoutWithCompletion:(void(^)(NSError * _Nullable error))completion {
    [[EMClient sharedClient] logout:YES completion:^(EMError *aError) {
        if (completion) completion(aError ? [NSError errorWithDomain:@"EMError"
                                                                code:aError.code
                                                            userInfo:@{NSLocalizedDescriptionKey: aError.errorDescription}] : nil);
    }];
}

- (void)sendMessageTo:(NSString *)targetId
              content:(NSString *)content
             chatType:(ChatType)chatType
           completion:(void(^)(EMChatMessage * _Nullable message, NSError * _Nullable error))completion {
    EMTextMessageBody *body = [[EMTextMessageBody alloc] initWithText:content];
    NSString *from = [EMClient sharedClient].currentUsername;
    EMChatMessage *message = [[EMChatMessage alloc] initWithConversationID:targetId
                                                                      from:from
                                                                        to:targetId
                                                                      body:body
                                                                       ext:nil];
    message.chatType = (EMChatType)chatType;

    [[EMClient sharedClient].chatManager sendMessage:message
                                            progress:nil
                                          completion:^(EMChatMessage *msg, EMError *error) {
        if (completion) {
            NSError *err = error ? [NSError errorWithDomain:@"EMError"
                                                       code:error.code
                                                   userInfo:@{NSLocalizedDescriptionKey: error.errorDescription}] : nil;
            completion(msg, err);
        }
    }];
}

@end
