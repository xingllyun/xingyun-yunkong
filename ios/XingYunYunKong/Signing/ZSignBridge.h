#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// ZSign 签名桥接。集成 ZSign 源码后（见 ios/ThirdParty/README.md）自动启用；
/// 未集成时 isAvailable 返回 NO，调用签名会返回明确的错误信息。
@interface ZSignBridge : NSObject

+ (BOOL)isAvailable;

+ (BOOL)signIPA:(NSString *)ipaPath
     outputPath:(NSString *)outputPath
        p12Path:(NSString *)p12Path
    p12Password:(NSString *)password
  provisionPath:(NSString *)provisionPath
       bundleId:(nullable NSString *)bundleId
    displayName:(nullable NSString *)displayName
        version:(nullable NSString *)version
          build:(nullable NSString *)build
          error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
