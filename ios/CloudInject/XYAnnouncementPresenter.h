#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 公告 / 升级弹窗展示器。所有 UI 操作均在主线程执行。
@interface XYAnnouncementPresenter : NSObject

+ (instancetype)shared;

/// 展示远程公告（六种模式：toast / system / beautified / ios / browser / html）
- (void)presentAnnouncement:(NSDictionary *)announcement;

/// 展示应用升级弹窗；弹窗关闭后调用 completion
- (void)presentUpdate:(NSDictionary *)update completion:(nullable void (^)(void))completion;

@end

NS_ASSUME_NONNULL_END
