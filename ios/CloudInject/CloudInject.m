#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>
#import "XYAnnouncementPresenter.h"

/// 注入 dylib 主入口：读取 config.json → 请求云端配置 → 展示升级 / 公告
/// 不 swizzle 原 App 方法，不调用私有 API。

static NSString *const kKeychainService = @"com.xingyun.cloudinject";
static NSString *const kKeychainAccount = @"device_id";
static NSString *const kLastRequestPrefix = @"xy_last_request_";
static NSString *const kAnnouncementHashPrefix = @"xy_announcement_hash_";
static const NSTimeInterval kMinRequestInterval = 300.0; // 5 分钟内不重复请求

static NSString *XYBundleIdentifier(void) {
    return NSBundle.mainBundle.bundleIdentifier ?: @"unknown.bundle";
}

static NSString *XYBundleVersion(void) {
    return [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";
}

static NSString *XYBundleBuild(void) {
    return [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"";
}

static NSString *XYSHA256Hex(NSString *input) {
    NSData *data = [input dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG) data.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", digest[i]];
    }
    return hex;
}

/// 设备标识：UUID，保存在 Keychain，卸载重装前保持不变
static NSString *XYDeviceIdentifier(void) {
    NSDictionary *query = @{
        (__bridge id) kSecClass: (__bridge id) kSecClassGenericPassword,
        (__bridge id) kSecAttrService: kKeychainService,
        (__bridge id) kSecAttrAccount: kKeychainAccount,
        (__bridge id) kSecReturnData: @YES,
        (__bridge id) kSecMatchLimit: (__bridge id) kSecMatchLimitOne,
    };
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef) query, &result);
    if (status == errSecSuccess && result != NULL) {
        NSData *data = (__bridge_transfer NSData *) result;
        NSString *value = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if (value.length >= 8) {
            return value;
        }
    }
    NSString *uuid = NSUUID.UUID.UUIDString;
    NSDictionary *add = @{
        (__bridge id) kSecClass: (__bridge id) kSecClassGenericPassword,
        (__bridge id) kSecAttrService: kKeychainService,
        (__bridge id) kSecAttrAccount: kKeychainAccount,
        (__bridge id) kSecValueData: [uuid dataUsingEncoding:NSUTF8StringEncoding],
        (__bridge id) kSecAttrAccessible: (__bridge id) kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    };
    SecItemAdd((__bridge CFDictionaryRef) add, NULL);
    return uuid;
}

static NSDictionary *XYLoadConfig(void) {
    NSMutableDictionary *config = [@{
        @"apiBaseUrl": @"https://ios.iocc.uno/api",
        @"channel": @"default",
        @"requestTimeout": @4,
    } mutableCopy];
    NSString *path = [NSBundle.mainBundle pathForResource:@"config" ofType:@"json"];
    if (path.length > 0) {
        NSData *data = [NSData dataWithContentsOfFile:path];
        id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if ([json isKindOfClass:NSDictionary.class]) {
            NSString *baseUrl = json[@"apiBaseUrl"];
            if ([baseUrl isKindOfClass:NSString.class] && baseUrl.length > 0) {
                config[@"apiBaseUrl"] = baseUrl;
            }
            NSString *channel = json[@"channel"];
            if ([channel isKindOfClass:NSString.class] && channel.length > 0) {
                config[@"channel"] = channel;
            }
            NSNumber *timeout = json[@"requestTimeout"];
            if ([timeout isKindOfClass:NSNumber.class]) {
                double value = timeout.doubleValue;
                if (value >= 1.0 && value <= 30.0) {
                    config[@"requestTimeout"] = @(value);
                }
            }
        }
    }
    return config;
}

static BOOL XYIsVersionNewer(NSString *newVersion, NSString *newBuild, NSString *currentVersion, NSString *currentBuild) {
    if (newVersion.length == 0) {
        return NO;
    }
    NSComparisonResult versionResult = [newVersion compare:currentVersion options:NSNumericSearch];
    if (versionResult == NSOrderedDescending) {
        return YES;
    }
    if (versionResult == NSOrderedSame && newBuild.length > 0 && currentBuild.length > 0) {
        return [newBuild compare:currentBuild options:NSNumericSearch] == NSOrderedDescending;
    }
    return NO;
}

@interface XYCloudInjectClient : NSObject
+ (void)start;
@end

@implementation XYCloudInjectClient

+ (void)start {
    NSString *bundleId = XYBundleIdentifier();
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *lastRequestKey = [kLastRequestPrefix stringByAppendingString:bundleId];
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSTimeInterval lastRequest = [defaults doubleForKey:lastRequestKey];
    if (lastRequest > 0 && now - lastRequest < kMinRequestInterval) {
        return;
    }

    NSDictionary *config = XYLoadConfig();
    NSString *baseUrl = [config[@"apiBaseUrl"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    while ([baseUrl hasSuffix:@"/"]) {
        baseUrl = [baseUrl substringToIndex:baseUrl.length - 1];
    }
    if (baseUrl.length == 0) {
        return;
    }
    NSURLComponents *components = [NSURLComponents componentsWithString:[baseUrl stringByAppendingString:@"/app/config"]];
    if (components == nil) {
        return;
    }
    components.queryItems = @[
        [NSURLQueryItem queryItemWithName:@"bundle_id" value:bundleId],
        [NSURLQueryItem queryItemWithName:@"version" value:XYBundleVersion()],
        [NSURLQueryItem queryItemWithName:@"build" value:XYBundleBuild()],
        [NSURLQueryItem queryItemWithName:@"channel" value:config[@"channel"]],
        [NSURLQueryItem queryItemWithName:@"device_id" value:XYDeviceIdentifier()],
        [NSURLQueryItem queryItemWithName:@"timestamp" value:[NSString stringWithFormat:@"%.0f", now]],
    ];

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:components.URL];
    request.HTTPMethod = @"GET";
    request.timeoutInterval = [config[@"requestTimeout"] doubleValue];
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"CloudInject/1.0" forHTTPHeaderField:@"User-Agent"];

    // 先占位，避免同一次启动内并发重复请求；失败时清除，下次启动可立即重试
    [defaults setDouble:now forKey:lastRequestKey];

    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            if (error != nil || data == nil) {
                [defaults removeObjectForKey:lastRequestKey];
                return;
            }
            if (![response isKindOfClass:NSHTTPURLResponse.class] || ((NSHTTPURLResponse *) response).statusCode != 200) {
                [defaults removeObjectForKey:lastRequestKey];
                return;
            }
            id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (![json isKindOfClass:NSDictionary.class] || [json[@"code"] intValue] != 0) {
                [defaults removeObjectForKey:lastRequestKey];
                return;
            }
            NSDictionary *payload = [json[@"data"] isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
            if (payload == nil) {
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                [self handlePayload:payload bundleId:bundleId];
            });
        }];
    [task resume];
}

+ (void)handlePayload:(NSDictionary *)payload bundleId:(NSString *)bundleId {
    NSDictionary *update = [payload[@"update"] isKindOfClass:NSDictionary.class] ? payload[@"update"] : nil;
    NSDictionary *announcement = [payload[@"announcement"] isKindOfClass:NSDictionary.class] ? payload[@"announcement"] : nil;

    void (^showAnnouncement)(void) = ^{
        if (announcement == nil) {
            return;
        }
        if ([self shouldShowAnnouncement:announcement bundleId:bundleId]) {
            [[XYAnnouncementPresenter shared] presentAnnouncement:announcement];
        }
    };

    if (update != nil) {
        NSString *newVersion = [update[@"version"] isKindOfClass:NSString.class] ? update[@"version"] : @"";
        NSString *newBuild = [update[@"build"] isKindOfClass:NSString.class] ? update[@"build"] : @"";
        if (XYIsVersionNewer(newVersion, newBuild, XYBundleVersion(), XYBundleBuild())) {
            [[XYAnnouncementPresenter shared] presentUpdate:update completion:showAnnouncement];
            return;
        }
    }
    showAnnouncement();
}

+ (BOOL)shouldShowAnnouncement:(NSDictionary *)announcement bundleId:(NSString *)bundleId {
    if (![announcement[@"smart_reminder"] boolValue]) {
        return YES;
    }
    NSString *title = [announcement[@"title"] isKindOfClass:NSString.class] ? announcement[@"title"] : @"";
    NSString *content = [announcement[@"content"] isKindOfClass:NSString.class] ? announcement[@"content"] : @"";
    NSString *mode = [announcement[@"mode"] isKindOfClass:NSString.class] ? announcement[@"mode"] : @"";
    NSString *hash = XYSHA256Hex([NSString stringWithFormat:@"%@\n%@\n%@", mode, title, content]);
    NSString *key = [kAnnouncementHashPrefix stringByAppendingString:bundleId];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *lastHash = [defaults stringForKey:key];
    if (lastHash != nil && [lastHash isEqualToString:hash]) {
        return NO;
    }
    [defaults setObject:hash forKey:key];
    return YES;
}

@end

__attribute__((constructor)) static void XYCloudInjectInit(void) {
    // 延迟 0.8 秒，等待主界面完成加载；全程在主线程执行
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t) (0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try {
            [XYCloudInjectClient start];
        } @catch (__unused NSException *exception) {
            // 失败静默，不影响宿主 App
        }
    });
}
