/*
 * SwapFixStatus.m — 运行状态页（0.9.0 新增）
 * 直接读 daemon 每 5 秒落盘的状态 JSON，显示：寻址模式、补丁项地址与校验结果、
 * swap 用量、冻结数、受保护进程档位。16.5 上偏移是否真的对上，一屏就能看出来。
 */
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

@interface PSListController : UIViewController
- (NSArray *)specifiers;
- (void)reloadSpecifiers;
@end

@interface PSSpecifier : NSObject
+ (id)groupSpecifierWithName:(NSString *)name;
- (void)setProperty:(id)value forKey:(NSString *)key;
@end

@interface SwapFixStatus : PSListController
@property (nonatomic, strong) NSTimer *timer;
@end

@implementation SwapFixStatus

#define STATUS_PATH @"/var/mobile/Library/Preferences/swapfix.status.json"

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"运行状态";
    [self reloadSpecifiers];
}

- (NSString *)statusText {
    NSData *d = [NSData dataWithContentsOfFile:STATUS_PATH];
    if (!d) return @"守护进程尚未写入状态。\n请确认 daemon 在跑：launchctl print system/com.gavin.swapfixd";
    id obj = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
    if (![obj isKindOfClass:[NSDictionary class]]) return @"状态文件解析失败。";

    NSDictionary *s = obj;
    NSMutableString *t = [NSMutableString string];
    [t appendFormat:@"版本 %@   寻址 %@   补丁 %@\n",
        s[@"version"] ?: @"-", s[@"mode"] ?: @"-", s[@"patch_mode"] ?: @"-"];

    NSDictionary *sw = s[@"swap"];
    if ([sw isKindOfClass:[NSDictionary class]]) {
        double used = [sw[@"used_mb"] doubleValue], total = [sw[@"total_mb"] doubleValue];
        if (total > 0) [t appendFormat:@"swap 已用 %.0fM / 总 %.0fM（%.0f%%）\n", used, total, used * 100.0 / total];
        else [t appendString:@"swap 未启用\n"];
    }
    [t appendFormat:@"冻结进程数 %@\n", s[@"freeze_count"] ?: @"-"];

    NSArray *res = s[@"resolve"];
    int ok = 0;
    if ([res isKindOfClass:[NSArray class]]) {
        for (NSDictionary *r in res) if ([r[@"ok"] boolValue]) ok++;
        [t appendFormat:@"\n内核变量命中 %d / %lu：\n", ok, (unsigned long)res.count];
        int shown = 0;
        for (NSDictionary *r in res) {
            if (shown >= 12) break;
            [t appendFormat:@"%@ %@ %llx（%@）\n",
                [r[@"ok"] boolValue] ? @"✓" : @"✗",
                r[@"name"] ?: @"-",
                [r[@"addr"] unsignedLongLongValue],
                r[@"mode"] ?: @"-"];
            shown++;
        }
    }

    NSArray *prot = s[@"protected"];
    if ([prot isKindOfClass:[NSArray class]] && prot.count) {
        [t appendString:@"\n受保护 App：\n"];
        int shown = 0;
        for (NSDictionary *p in prot) {
            if (shown >= 8) { [t appendString:@"…\n"]; break; }
            [t appendFormat:@"%@  band %@%@\n", p[@"name"] ?: p[@"bid"],
                p[@"band"] ?: @0, [p[@"running"] boolValue] ? @"" : @"（未运行）"];
            shown++;
        }
    }
    return t;
}

- (NSArray *)specifiers {
    PSSpecifier *g = [PSSpecifier groupSpecifierWithName:@"状态（每 2 秒刷新）"];
    [g setProperty:[self statusText] forKey:@"footerText"];
    return @[g];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.timer invalidate];
    __weak SwapFixStatus *weakSelf = self;
    self.timer = [NSTimer timerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *tm) {
        [weakSelf reloadSpecifiers];
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.timer invalidate];
    self.timer = nil;
}

@end
