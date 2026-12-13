#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <sys/sysctl.h>
#include <string.h>

@interface PSListController : UIViewController
- (UITableView *)table;
- (NSArray *)specifiers;
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (void)reloadSpecifiers;
@end

static void sf_set_specs(id self, NSArray *specs) {
    Ivar iv = class_getInstanceVariable([PSListController class], "_specifiers");
    if (iv) object_setIvar(self, iv, specs);
}

@interface SwapFix : PSListController
@property (nonatomic, strong) NSTimer *refreshTimer;
@end

@implementation SwapFix

- (id)swapAllValue:(id)spec {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.gavin.swapfix"];
    id v = [d objectForKey:@"swap_all_apps"];
    return v ? @([v boolValue]) : @YES;
}

- (void)setSwapAllValue:(id)value specifier:(id)spec {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.gavin.swapfix"];
    [d setBool:[value boolValue] forKey:@"swap_all_apps"];
    [d synchronize];
}

- (id)locateValue:(id)spec {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.gavin.swapfix"];
    id v = [d objectForKey:@"locate_enable"];
    return v ? @([v boolValue]) : @YES;
}

- (void)setLocateValue:(id)value specifier:(id)spec {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.gavin.swapfix"];
    [d setBool:[value boolValue] forKey:@"locate_enable"];
    [d synchronize];
}

- (void)ensureDefaults {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.gavin.swapfix"];
    if (![d objectForKey:@"swap_all_apps"]) [d setBool:YES forKey:@"swap_all_apps"];
    if (![d objectForKey:@"swap_gb"]) [d setObject:@"2" forKey:@"swap_gb"];
    [d synchronize];
}

- (void)installFooter {
    if (!self.table || self.table.tableFooterView) return;
    CGFloat w = self.view.bounds.size.width;
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 120)];

    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16, 16, w - 32, 44)];
    l.text = @"免费插件，任何人不得收费\n更多lcd护眼交流，关注b站 Gavin小明";
    l.numberOfLines = 2;
    l.textAlignment = NSTextAlignmentCenter;
    l.font = [UIFont systemFontOfSize:13];
    l.textColor = [UIColor grayColor];
    [v addSubview:l];

    UIButton *bb = [UIButton buttonWithType:UIButtonTypeSystem];
    bb.frame = CGRectMake(16, 68, w - 32, 34);
    [bb setTitle:@"点击留言你的想法和反馈bug" forState:UIControlStateNormal];
    bb.titleLabel.font = [UIFont systemFontOfSize:14];
    [bb addTarget:self action:@selector(openBili) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:bb];

    self.table.tableFooterView = v;
}

- (void)updateSwapHeader {
    if (!self.table) return;
    CGFloat w = self.view.bounds.size.width;
    UILabel *h = (UILabel *)self.table.tableHeaderView;
    if (![h isKindOfClass:[UILabel class]]) {
        h = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, w, 34)];
        h.textAlignment = NSTextAlignmentCenter;
        h.font = [UIFont systemFontOfSize:12];
        h.textColor = [UIColor grayColor];
        h.backgroundColor = [UIColor clearColor];
        self.table.tableHeaderView = h;
    }
    h.frame = CGRectMake(0, 0, w, 34);

    struct xsw_usage {
        uint64_t total;
        uint64_t avail;
        uint64_t used;
        uint32_t pagesize;
        int32_t encrypted;
    } u;
    size_t len = sizeof(u);
    memset(&u, 0, sizeof(u));
    if (sysctlbyname("vm.swapusage", &u, &len, NULL, 0) != 0 || len < 24) {
        h.text = @"swap: 读取失败";
        return;
    }
    double total = u.total / 1048576.0;
    double used = u.used / 1048576.0;
    if (total <= 0) {
        h.text = @"swap: 未启用";
    } else {
        h.text = [NSString stringWithFormat:@"swap 已用 %.0fM / 总 %.0fM（%.1f%%）",
                  used, total, used * 100.0 / total];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self updateSwapHeader];
    [self.refreshTimer invalidate];
    __weak SwapFix *weakSelf = self;
    NSTimer *t = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
        [weakSelf updateSwapHeader];
    }];
    self.refreshTimer = t;
    [[NSRunLoop mainRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.refreshTimer invalidate];
    self.refreshTimer = nil;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self ensureDefaults];
    [self updateSwapHeader];
    [self installFooter];
}

- (void)openBili {
    NSURL *app = [NSURL URLWithString:@"bilibili://space/41717335"];
    NSURL *web = [NSURL URLWithString:@"https://space.bilibili.com/41717335"];
    UIApplication *u = [UIApplication sharedApplication];
    if (@available(iOS 10.0, *)) {
        [u openURL:app options:@{} completionHandler:^(BOOL ok) {
            if (!ok) [u openURL:web options:@{} completionHandler:nil];
        }];
    } else {
        if (![u openURL:app]) [u openURL:web];
    }
}

- (void)doRespring {
    double now = [[NSDate date] timeIntervalSince1970];
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.gavin.swapfix"];
    [d setObject:[NSString stringWithFormat:@"%.0f", now] forKey:@"respring_request"];
    [d setObject:[NSString stringWithFormat:@"%.0f", now] forKey:@"cap_applied_at"];
    [d synchronize];
    [[NSFileManager defaultManager] createFileAtPath:@"/var/mobile/swapfix.respring"
                                            contents:[NSData data] attributes:nil];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"正在注销"
                                                              message:@"守护进程会在几秒内重启桌面"
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:a animated:YES completion:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [a dismissViewControllerAnimated:YES completion:nil]; });
}

- (NSArray *)specifiers {
    NSArray *s = nil;
    @try { s = [super specifiers]; } @catch (NSException *e) { s = nil; }
    if (!s.count) s = [self loadSpecifiersFromPlistName:@"Root" target:self];
    if (s) sf_set_specs(self, s);
    return s;
}
@end
