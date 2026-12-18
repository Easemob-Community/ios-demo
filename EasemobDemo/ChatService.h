#import <Foundation/Foundation.h>
#import <HyphenateChat/HyphenateChat.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, ChatType) {
    ChatTypeSingle   = EMChatTypeChat,
    ChatTypeGroup    = EMChatTypeGroupChat,
    ChatTypeChatRoom = EMChatTypeChatRoom,
};

@interface ChatService : NSObject

+ (instancetype)shared;

- (void)loginWithUserId:(NSString *)userId
                  token:(NSString *)token
             completion:(void(^)(NSError * _Nullable error))completion;

- (void)logoutWithCompletion:(void(^)(NSError * _Nullable error))completion;

- (void)sendMessageTo:(NSString *)targetId
              content:(NSString *)content
             chatType:(ChatType)chatType
           completion:(void(^)(EMChatMessage * _Nullable message, NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
