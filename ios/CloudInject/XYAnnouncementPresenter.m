#import "XYAnnouncementPresenter.h"
#import <WebKit/WebKit.h>

#pragma mark - 模型

@interface XYDialogButton : NSObject
@property (nonatomic, copy) NSString *slot;   // confirm / cancel / extra
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *action; // none / close / open_url / copy
@property (nonatomic, copy) NSString *url;
@end

@implementation XYDialogButton
@end

#pragma mark - 工具函数

static UIWindow *XYKeyWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive) {
            continue;
        }
        if ([scene isKindOfClass:UIWindowScene.class]) {
            UIWindowScene *windowScene = (UIWindowScene *)scene;
            for (UIWindow *window in windowScene.windows) {
                if (window.isKeyWindow) {
                    return window;
                }
            }
            if (windowScene.windows.firstObject) {
                return windowScene.windows.firstObject;
            }
        }
    }
    // 兜底：遍历所有已连接的窗口场景（不要求处于前台激活状态）
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:UIWindowScene.class]) {
            UIWindow *window = ((UIWindowScene *)scene).windows.firstObject;
            if (window) {
                return window;
            }
        }
    }
    return nil;
}

static UIViewController *XYTopViewController(void) {
    UIViewController *controller = XYKeyWindow().rootViewController;
    while (controller.presentedViewController && !controller.presentedViewController.isBeingDismissed) {
        controller = controller.presentedViewController;
    }
    if ([controller isKindOfClass:UINavigationController.class]) {
        controller = ((UINavigationController *)controller).topViewController ?: controller;
    } else if ([controller isKindOfClass:UITabBarController.class]) {
        controller = ((UITabBarController *)controller).selectedViewController ?: controller;
    }
    return controller;
}

static BOOL XYValidURL(NSString *url) {
    if (![url isKindOfClass:NSString.class] || url.length == 0) {
        return NO;
    }
    NSURLComponents *components = [NSURLComponents componentsWithString:url];
    if (!components || components.scheme.length == 0 || components.host.length == 0) {
        return NO;
    }
    NSString *scheme = components.scheme.lowercaseString;
    return [scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"];
}

static UIColor *XYColorFromHex(NSString *hex, UIColor *fallback) {
    if (![hex isKindOfClass:NSString.class] || hex.length != 7 || ![hex hasPrefix:@"#"]) {
        return fallback;
    }
    unsigned int rgb = 0;
    NSScanner *scanner = [NSScanner scannerWithString:[hex substringFromIndex:1]];
    if (![scanner scanHexInt:&rgb]) {
        return fallback;
    }
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:1.0];
}

/// 白名单式清理：移除脚本、iframe、表单、内联事件与 javascript: 协议
static NSString *XYStripDangerousHTML(NSString *html) {
    if (![html isKindOfClass:NSString.class] || html.length == 0) {
        return @"";
    }
    NSString *result = html;
    NSArray<NSString *> *patterns = @[
        @"(?is)<script[^>]*>.*?</script>",
        @"(?is)<script[^>]*/?>",
        @"(?is)<iframe[^>]*>.*?</iframe>",
        @"(?is)<iframe[^>]*/?>",
        @"(?is)<object[^>]*>.*?</object>",
        @"(?is)<embed[^>]*/?>",
        @"(?is)<form[^>]*>.*?</form>",
        @"(?is)<style[^>]*>.*?</style>",
        @"(?i)\\son[a-z]+\\s*=\\s*(\"[^\"]*\"|'[^']*'|[^\\s>]+)",
        @"(?i)javascript\\s*:",
        @"(?i)data\\s*:\\s*text/html",
    ];
    for (NSString *pattern in patterns) {
        result = [result stringByReplacingOccurrencesOfString:pattern
                                                   withString:@""
                                                      options:NSRegularExpressionSearch
                                                        range:NSMakeRange(0, result.length)];
    }
    return result;
}

static NSString *XYHTMLDocument(NSString *title, NSString *content, NSString *themeHex) {
    NSString *body = XYStripDangerousHTML(content);
    NSMutableString *html = [NSMutableString stringWithFormat:
        @"<!doctype html><html><head><meta charset='utf-8'>"
         "<meta name='viewport' content='width=device-width,initial-scale=1,maximum-scale=1'>"
         "<style>body{margin:0;padding:14px 4px;font-family:-apple-system,BlinkMacSystemFont,'PingFang SC',sans-serif;"
         "font-size:15px;line-height:1.65;color:#333;word-break:break-word;background:transparent}"
         "@media(prefers-color-scheme:dark){body{color:#e8e8ea}}"
         "h1,h2,h3,h4{font-size:17px;margin:0 0 10px}p{margin:0 0 10px}"
         "img{max-width:100%%;height:auto;border-radius:8px}a{color:%@}"
         "*{max-width:100%%}</style></head><body>", themeHex];
    if (title.length > 0) {
        [html appendFormat:@"<h3>%@</h3>", XYStripDangerousHTML(title)];
    }
    [html appendFormat:@"%@</body></html>", body];
    return html;
}

static NSArray<XYDialogButton *> *XYButtonsFromPayload(NSDictionary *payload, BOOL skipCancelSlot) {
    NSMutableArray<XYDialogButton *> *list = [NSMutableArray array];
    NSArray<NSString *> *slots = @[@"confirm", @"cancel", @"extra"];
    NSArray<NSString *> *actions = @[@"none", @"close", @"open_url", @"copy"];
    for (NSString *slot in slots) {
        if (skipCancelSlot && [slot isEqualToString:@"cancel"]) {
            continue;
        }
        id rawText = payload[[NSString stringWithFormat:@"%@_text", slot]];
        if (![rawText isKindOfClass:NSString.class]) {
            continue;
        }
        NSString *text = [(NSString *)rawText stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length == 0) {
            continue;
        }
        id rawAction = payload[[NSString stringWithFormat:@"%@_action", slot]];
        NSString *action = [rawAction isKindOfClass:NSString.class] ? rawAction : @"close";
        if (![actions containsObject:action]) {
            action = @"close";
        }
        id rawURL = payload[[NSString stringWithFormat:@"%@_url", slot]];
        NSString *url = [rawURL isKindOfClass:NSString.class] ? rawURL : @"";
        if ([action isEqualToString:@"open_url"] && !XYValidURL(url)) {
            action = @"close";
            url = @"";
        }
        if (![action isEqualToString:@"open_url"]) {
            url = @"";
        }
        XYDialogButton *button = [XYDialogButton new];
        button.slot = slot;
        button.text = text;
        button.action = action;
        button.url = url;
        [list addObject:button];
    }
    return list;
}

static void XYPerformAction(XYDialogButton *button, NSDictionary *payload) {
    if (!button) {
        return;
    }
    if ([button.action isEqualToString:@"open_url"] && XYValidURL(button.url)) {
        NSURL *url = [NSURL URLWithString:button.url];
        dispatch_async(dispatch_get_main_queue(), ^{
            [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
        });
    } else if ([button.action isEqualToString:@"copy"]) {
        NSString *text = button.url.length > 0 ? button.url : ([payload[@"content"] isKindOfClass:NSString.class] ? payload[@"content"] : @"");
        UIPasteboard.generalPasteboard.string = text ?: @"";
        // 轻提示由调用方展示
    }
}

static void XYShowToastText(NSString *text, NSTimeInterval duration) {
    if (text.length == 0) {
        return;
    }
    UIWindow *window = XYKeyWindow();
    if (!window) {
        return;
    }
    UIView *container = [UIView new];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    container.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.82];
    container.layer.cornerRadius = 12;
    container.layer.masksToBounds = YES;

    UILabel *label = [UILabel new];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = text;
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    [container addSubview:label];
    [window addSubview:container];

    [NSLayoutConstraint activateConstraints:@[
        [label.topAnchor constraintEqualToAnchor:container.topAnchor constant:12],
        [label.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-12],
        [label.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:16],
        [label.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-16],
        [container.centerXAnchor constraintEqualToAnchor:window.centerXAnchor],
        [container.centerYAnchor constraintEqualToAnchor:window.centerYAnchor],
        [container.leadingAnchor constraintGreaterThanOrEqualToAnchor:window.leadingAnchor constant:32],
        [container.trailingAnchor constraintLessThanOrEqualToAnchor:window.trailingAnchor constant:-32],
    ]];

    container.alpha = 0;
    [UIView animateWithDuration:0.2 animations:^{
        container.alpha = 1;
    } completion:^(__unused BOOL finished) {
        [UIView animateWithDuration:0.25 delay:duration options:0 animations:^{
            container.alpha = 0;
        } completion:^(__unused BOOL done) {
            [container removeFromSuperview];
        }];
    }];
}

static UIView *XYWrapView(UIView *view, UIEdgeInsets insets) {
    UIView *container = [UIView new];
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
        [view.topAnchor constraintEqualToAnchor:container.topAnchor constant:insets.top],
        [view.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-insets.bottom],
        [view.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:insets.left],
        [view.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-insets.right],
    ]];
    return container;
}

#pragma mark - 自定义卡片弹窗（beautified / html / browser）

@interface XYCardViewController : UIViewController
@property (nonatomic, strong) NSDictionary *payload;
@property (nonatomic, strong) NSArray<XYDialogButton *> *buttons;
@property (nonatomic, assign) BOOL cancelable;
@property (nonatomic, assign) BOOL useWebView;
@property (nonatomic, assign) BOOL browserChrome;
@property (nonatomic, assign) BOOL beautified;
@property (nonatomic, strong) UIColor *themeColor;
@property (nonatomic, copy) NSString *themeHex;
@end

@implementation XYCardViewController

- (instancetype)init {
    if (self = [super init]) {
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    [self buildUI];
}

- (void)buildUI {
    NSString *title = [self.payload[@"title"] isKindOfClass:NSString.class] ? self.payload[@"title"] : @"";
    NSString *content = [self.payload[@"content"] isKindOfClass:NSString.class] ? self.payload[@"content"] : @"";
    UIColor *theme = self.themeColor ?: [UIColor colorWithRed:0.0 green:0.522 blue:0.467 alpha:1.0];

    if (self.buttons.count == 0) {
        XYDialogButton *close = [XYDialogButton new];
        close.slot = @"confirm";
        close.text = @"关闭";
        close.action = @"close";
        close.url = @"";
        self.buttons = @[close];
    }

    UIView *dim = [UIView new];
    dim.translatesAutoresizingMaskIntoConstraints = NO;
    dim.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
    [self.view addSubview:dim];
    [NSLayoutConstraint activateConstraints:@[
        [dim.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [dim.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [dim.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [dim.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    ]];
    if (self.cancelable) {
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(backdropTapped)];
        [dim addGestureRecognizer:tap];
    }

    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = UIColor.systemBackgroundColor;
    card.layer.cornerRadius = 18;
    card.layer.masksToBounds = YES;
    [self.view addSubview:card];

    NSLayoutConstraint *width = [card.widthAnchor constraintEqualToConstant:340];
    width.priority = 750;
    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        width,
        [card.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor constant:20],
        [card.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-20],
        [card.topAnchor constraintGreaterThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16],
        [card.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-16],
    ]];

    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
    ]];

    // 标题 / 浏览器顶栏
    if (self.beautified) {
        UIView *header = [UIView new];
        header.backgroundColor = theme;
        UILabel *label = [UILabel new];
        label.translatesAutoresizingMaskIntoConstraints = NO;
        label.text = title;
        label.textColor = UIColor.whiteColor;
        label.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 2;
        [header addSubview:label];
        [NSLayoutConstraint activateConstraints:@[
            [label.topAnchor constraintEqualToAnchor:header.topAnchor constant:16],
            [label.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-16],
            [label.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:18],
            [label.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-18],
        ]];
        [stack addArrangedSubview:header];
    } else if (self.browserChrome) {
        UIView *bar = [UIView new];
        bar.backgroundColor = UIColor.secondarySystemBackgroundColor;
        UILabel *label = [UILabel new];
        label.translatesAutoresizingMaskIntoConstraints = NO;
        label.text = title;
        label.textColor = UIColor.secondaryLabelColor;
        label.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        label.textAlignment = NSTextAlignmentCenter;
        label.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [bar addSubview:label];
        [NSLayoutConstraint activateConstraints:@[
            [label.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
            [label.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:14],
            [label.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-14],
            [bar.heightAnchor constraintEqualToConstant:40],
        ]];
        [stack addArrangedSubview:bar];
    } else if (!self.useWebView) {
        UILabel *label = [UILabel new];
        label.text = title;
        label.textColor = UIColor.labelColor;
        label.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 2;
        [stack addArrangedSubview:XYWrapView(label, UIEdgeInsetsMake(20, 18, 10, 18))];
    }

    // 内容区
    if (self.useWebView) {
        WKWebViewConfiguration *configuration = [WKWebViewConfiguration new];
        if (@available(iOS 14.0, *)) {
            configuration.defaultWebpagePreferences.allowsContentJavaScript = NO;
        }
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = NO;
        WKWebView *webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:configuration];
        webView.translatesAutoresizingMaskIntoConstraints = NO;
        webView.opaque = NO;
        webView.backgroundColor = UIColor.clearColor;
        webView.scrollView.backgroundColor = UIColor.clearColor;
        webView.scrollView.bounces = YES;
        NSString *html = XYHTMLDocument(self.browserChrome ? @"" : title, content, self.themeHex ?: @"#008577");
        [webView loadHTMLString:html baseURL:nil];
        [stack addArrangedSubview:webView];
        [webView.heightAnchor constraintEqualToConstant:self.browserChrome ? 330 : 290].active = YES;
    } else {
        UIScrollView *scrollView = [UIScrollView new];
        scrollView.translatesAutoresizingMaskIntoConstraints = NO;
        scrollView.alwaysBounceVertical = NO;
        UILabel *label = [UILabel new];
        label.translatesAutoresizingMaskIntoConstraints = NO;
        label.text = content;
        label.textColor = UIColor.secondaryLabelColor;
        label.font = [UIFont systemFontOfSize:15];
        label.numberOfLines = 0;
        label.lineBreakMode = NSLineBreakByWordWrapping;
        [scrollView addSubview:label];
        [NSLayoutConstraint activateConstraints:@[
            [label.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor],
            [label.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor],
            [label.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor],
            [label.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor],
            [label.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor],
            [scrollView.heightAnchor constraintLessThanOrEqualToConstant:240],
        ]];
        [stack addArrangedSubview:XYWrapView(scrollView, UIEdgeInsetsMake(2, 18, 16, 18))];
    }

    // 按钮区
    UIStackView *buttonStack = [UIStackView new];
    buttonStack.axis = UILayoutConstraintAxisVertical;
    buttonStack.spacing = 8;
    for (NSUInteger i = 0; i < self.buttons.count; i++) {
        XYDialogButton *model = self.buttons[i];
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = (NSInteger)i;
        [button setTitle:model.text forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        button.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        button.layer.cornerRadius = 10;
        button.layer.masksToBounds = YES;
        if (i == 0) {
            button.backgroundColor = theme;
            [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        } else {
            button.backgroundColor = UIColor.secondarySystemBackgroundColor;
            [button setTitleColor:theme forState:UIControlStateNormal];
        }
        [button.heightAnchor constraintEqualToConstant:44].active = YES;
        [button addTarget:self action:@selector(buttonTapped:) forControlEvents:UIControlEventTouchUpInside];
        [buttonStack addArrangedSubview:button];
    }
    [stack addArrangedSubview:XYWrapView(buttonStack, UIEdgeInsetsMake(0, 18, 18, 18))];
}

- (void)buttonTapped:(UIButton *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || (NSUInteger)index >= self.buttons.count) {
        return;
    }
    XYDialogButton *button = self.buttons[(NSUInteger)index];
    XYPerformAction(button, self.payload);
    if ([button.action isEqualToString:@"copy"]) {
        XYShowToastText(@"已复制到剪贴板", 1.2);
    }
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)backdropTapped {
    if (!self.cancelable) {
        return;
    }
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

#pragma mark - 展示器

@implementation XYAnnouncementPresenter

+ (instancetype)shared {
    static XYAnnouncementPresenter *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[XYAnnouncementPresenter alloc] init];
    });
    return instance;
}

- (UIColor *)defaultThemeColor {
    return [UIColor colorWithRed:0.0 green:0.522 blue:0.467 alpha:1.0];
}

- (void)presentAnnouncement:(NSDictionary *)announcement {
    if (![announcement isKindOfClass:NSDictionary.class]) {
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *top = XYTopViewController();
        if (!top) {
            return;
        }
        NSString *mode = [announcement[@"mode"] isKindOfClass:NSString.class] ? announcement[@"mode"] : @"ios";
        NSString *title = [announcement[@"title"] isKindOfClass:NSString.class] ? announcement[@"title"] : @"";
        NSString *content = [announcement[@"content"] isKindOfClass:NSString.class] ? announcement[@"content"] : @"";
        NSString *themeHex = [announcement[@"theme_color"] isKindOfClass:NSString.class] ? announcement[@"theme_color"] : @"#008577";
        UIColor *theme = XYColorFromHex(themeHex, [self defaultThemeColor]);
        BOOL cancelable = [announcement[@"cancelable"] boolValue];
        NSArray<XYDialogButton *> *buttons = XYButtonsFromPayload(announcement, NO);

        if ([mode isEqualToString:@"toast"]) {
            NSMutableString *text = [NSMutableString string];
            if (title.length > 0) {
                [text appendString:title];
            }
            if (content.length > 0) {
                if (text.length > 0) {
                    [text appendString:@"\n"];
                }
                [text appendString:content];
            }
            XYShowToastText(text, 2.6);
            return;
        }

        if ([mode isEqualToString:@"system"] || [mode isEqualToString:@"ios"]) {
            [self presentAlertForPayload:announcement
                                 buttons:buttons
                              cancelable:cancelable
                                   force:NO
                                   theme:[mode isEqualToString:@"system"] ? nil : theme
                              completion:nil];
            return;
        }

        // beautified / html / browser 使用自定义卡片
        XYCardViewController *controller = [XYCardViewController new];
        controller.payload = announcement;
        controller.buttons = buttons;
        controller.cancelable = cancelable;
        controller.themeColor = theme;
        controller.themeHex = themeHex;
        controller.beautified = [mode isEqualToString:@"beautified"];
        controller.useWebView = [mode isEqualToString:@"html"] || [mode isEqualToString:@"browser"];
        controller.browserChrome = [mode isEqualToString:@"browser"];
        [top presentViewController:controller animated:YES completion:nil];
    });
}

- (void)presentUpdate:(NSDictionary *)update completion:(void (^)(void))completion {
    if (![update isKindOfClass:NSDictionary.class]) {
        if (completion) {
            completion();
        }
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL force = [update[@"force_update"] boolValue];
        BOOL cancelable = !force && [update[@"cancelable"] boolValue];
        NSArray<XYDialogButton *> *buttons = XYButtonsFromPayload(update, force);
        if (buttons.count == 0) {
            NSString *downloadURL = [update[@"download_url"] isKindOfClass:NSString.class] ? update[@"download_url"] : @"";
            NSString *confirmText = [update[@"confirm_text"] isKindOfClass:NSString.class] && [update[@"confirm_text"] length] > 0
                ? update[@"confirm_text"] : @"立即更新";
            XYDialogButton *fallback = [XYDialogButton new];
            fallback.slot = @"confirm";
            fallback.text = confirmText;
            fallback.action = XYValidURL(downloadURL) ? @"open_url" : @"close";
            fallback.url = downloadURL;
            buttons = @[fallback];
        }
        [self presentAlertForPayload:update
                             buttons:buttons
                          cancelable:cancelable
                               force:force
                               theme:[self defaultThemeColor]
                          completion:completion];
    });
}

- (void)presentAlertForPayload:(NSDictionary *)payload
                       buttons:(NSArray<XYDialogButton *> *)buttons
                    cancelable:(BOOL)cancelable
                         force:(BOOL)force
                         theme:(UIColor *)theme
                    completion:(void (^)(void))completion {
    UIViewController *top = XYTopViewController();
    if (!top) {
        if (completion) {
            completion();
        }
        return;
    }
    NSString *title = [payload[@"title"] isKindOfClass:NSString.class] ? payload[@"title"] : @"";
    NSString *content = [payload[@"content"] isKindOfClass:NSString.class] ? payload[@"content"] : @"";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title.length > 0 ? title : nil
                                                                   message:content.length > 0 ? content : nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    if (theme) {
        alert.view.tintColor = theme;
    }

    XYDialogButton *cancelSlotButton = nil;
    NSMutableArray<XYDialogButton *> *normalButtons = [NSMutableArray array];
    for (XYDialogButton *button in buttons) {
        if ([button.slot isEqualToString:@"cancel"]) {
            cancelSlotButton = button;
        } else {
            [normalButtons addObject:button];
        }
    }

    __weak typeof(self) weakSelf = self;
    void (^finish)(void) = ^{
        (void)weakSelf;
        if (completion) {
            completion();
        }
    };

    for (XYDialogButton *button in normalButtons) {
        [alert addAction:[UIAlertAction actionWithTitle:button.text style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            XYPerformAction(button, payload);
            if ([button.action isEqualToString:@"copy"]) {
                XYShowToastText(@"已复制到剪贴板", 1.2);
            }
            finish();
        }]];
    }
    if (cancelSlotButton && !force) {
        [alert addAction:[UIAlertAction actionWithTitle:cancelSlotButton.text style:UIAlertActionStyleCancel handler:^(__unused UIAlertAction *action) {
            XYPerformAction(cancelSlotButton, payload);
            finish();
        }]];
    }

    NSInteger actionCount = (NSInteger)normalButtons.count + ((cancelSlotButton && !force) ? 1 : 0);
    if (actionCount == 0) {
        [alert addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:^(__unused UIAlertAction *action) {
            finish();
        }]];
    } else if (cancelable && !cancelSlotButton && !force) {
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(__unused UIAlertAction *action) {
            finish();
        }]];
    }

    // iPad 上必须提供 popover 锚点，否则会崩溃
    UIPopoverPresentationController *popover = alert.popoverPresentationController;
    if (popover) {
        popover.sourceView = top.view;
        popover.sourceRect = CGRectMake(CGRectGetMidX(top.view.bounds), CGRectGetMidY(top.view.bounds), 1, 1);
        popover.permittedArrowDirections = 0;
    }
    [top presentViewController:alert animated:YES completion:nil];
}

@end
