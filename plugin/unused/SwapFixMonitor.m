#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

@interface PSListController : UIViewController
- (void)reloadSpecifiers;
@end

@interface PSSpecifier : NSObject
+ (id)groupSpecifierWithName:(NSString *)name;
- (void)setProperty:(id)value forKey:(NSString *)key;
@end

@interface SwapFixMonitor : PSListController
@property (nonatomic, strong) NSTimer *timer;
@end

@implementation SwapFixMonitor

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"运行状态";
    [self reloadSpecifiers];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.timer invalidate];
    __weak SwapFixMonitor *weakSelf = self;
    NSTimer *t = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
        [weakSelf reloadSpecifiers];
    }];
    self.timer = t;
    [[NSRunLoop mainRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.timer invalidate];
    self.timer = nil;
}

- (NSString *)nameForBid:(NSString *)bid fallback:(NSString *)name {
    if ([bid isEqualToString:@"com.tencent.xin"]) return @"微信";
    if ([bid isEqualToString:@"com.tencent.qy.xin"]) return @"企业微信";
    if ([bid isEqualToString:@"com.tencent.meeting"]) return @"腾讯会议";
    if (name && ![name isEqualToString:bid]) return name;
    return bid ?: @"?";
}

- (NSString *)statusText {
    NSData *data = [NSData dataWithContentsOfFile:@"/var/mobile/Library/Preferences/swapfix.status.json"];
    if (!data) return @"等待原生守护进程写入状态…\n\n请确认 com.gavin.swapfixd 正在运行。";
    NSDictionary *d = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![d isKindOfClass:[NSDictionary class]]) return @"状态文件解析失败";

    double total = [d[@"swap"][@"total"] doubleValue];
    double used = [d[@"swap"][@"used"] doubleValue];
    int fc = [d[@"freeze_count"] intValue];
    NSArray *prot = d[@"protected"];
    NSArray *running = d[@"running"];
    if (![prot isKindOfClass:[NSArray class]]) prot = @[];
    if (![running isKindOfClass:[NSArray class]]) running = @[];

    NSMutableString *s = [NSMutableString string];
    [s appendFormat:@"swap: %.0fM / %.0fM", used, total];
    if (total > 0) [s appendFormat:@"（%.1f%%）", used * 100.0 / total];
    [s appendString:@"\n"];
    [s appendFormat:@"冻结进程: %d 个\n", fc];
    [s appendFormat:@"运行中 App: %lu 个\n\n", (unsigned long)running.count];

    [s appendString:@"【保护 App】\n"];
    for (NSDictionary *r in prot) {
        NSString *bid = r[@"bid"];
        NSString *name = [self nameForBid:bid fallback:r[@"name"]];
        if (![r[@"running"] boolValue]) {
            [s appendFormat:@"%@  未运行\n", name];
        } else {
            int band = [r[@"band"] intValue];
            BOOL frozen = [r[@"frozen"] boolValue];
            [s appendFormat:@"%@  band %d  %@  frozen=%@\n", name, band,
             (band >= 95 ? @"✅ 已保护" : @"⚠️ 未在保护档"), frozen ? @"是" : @"否"];
        }
    }

    [s appendString:@"\n【已冻结】\n"];
    int nf = 0;
    for (NSDictionary *r in running) {
        if (![r[@"frozen"] boolValue]) continue;
        nf++;
        [s appendFormat:@"%@  band %d\n", r[@"name"] ?: r[@"bid"], [r[@"band"] intValue]];
    }
    if (nf == 0) [s appendString:@"（当前没有冻结的 App）\n"];

    [s appendString:@"\n【运行中未冻结】\n"];
    int shown = 0;
    for (NSDictionary *r in running) {
        if ([r[@"frozen"] boolValue]) continue;
        if (shown >= 12) { [s appendString:@"…\n"]; break; }
        [s appendFormat:@"%@  band %d\n", r[@"name"] ?: r[@"bid"], [r[@"band"] intValue]];
        shown++;
    }
    [s appendString:@"\n注：frozen=是表示带冻结标记；具体页在压缩器还是 swap 由系统按需决定，无法逐 App 精确统计。"];
    return s;
}

- (NSArray *)specifiers {
    PSSpecifier *g = [PSSpecifier groupSpecifierWithName:@"运行状态（每秒刷新）"];
    [g setProperty:[self statusText] forKey:@"footerText"];
    return @[g];
}

@end
