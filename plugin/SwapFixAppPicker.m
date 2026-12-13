#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>

@interface PSListController : UIViewController
- (UITableView *)table;
- (NSArray *)specifiers;
- (void)reloadSpecifiers;
@end

@interface PSSpecifier : NSObject
+ (id)preferenceSpecifierNamed:(NSString *)name target:(id)target set:(SEL)set get:(SEL)get
                        detail:(Class)detail cell:(long)cell edit:(Class)edit;
+ (id)groupSpecifierWithName:(NSString *)name;
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
@end

enum { PSGroupCell = 0, PSSwitchCell = 6 };

@interface SwapFixAppPicker : PSListController <UISearchBarDelegate>
@property (nonatomic, strong) NSArray *apps;
@property (nonatomic, strong) NSMutableSet *selected;
@property (nonatomic, copy) NSString *query;
@end

@implementation SwapFixAppPicker

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"保护 App";
    UISearchBar *sb = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 56)];
    sb.delegate = self;
    sb.placeholder = @"搜索 App 名称或 Bundle ID";
    self.table.tableHeaderView = sb;
    self.selected = [NSMutableSet set];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [self loadApps];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self reloadSpecifiers];
        });
    });
}

- (void)loadApps {
    NSMutableArray *out = [NSMutableArray array];
    dlopen("/System/Library/PrivateFrameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_LAZY);
    Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
    if (wsClass) {
        id ws = [(id)wsClass performSelector:@selector(defaultWorkspace)];
        NSArray *all = [ws performSelector:@selector(allInstalledApplications)];
        for (id proxy in all) {
            NSString *bid = [proxy performSelector:@selector(bundleIdentifier)];
            NSString *name = [proxy performSelector:@selector(localizedName)];
            if (!bid.length || !name.length) continue;
            if ([bid hasPrefix:@"com.apple."]) continue;
            NSURL *url = nil;
            @try { url = [proxy performSelector:@selector(bundleURL)]; } @catch (id e) { }
            NSString *path = url.path ?: @"";
            if (path.length &&
                ![path containsString:@"/var/containers/Bundle/Application/"] &&
                ![path containsString:@"/Applications/"]) continue;
            [out addObject:@{@"bid": bid, @"name": name}];
        }
    }
    if (!out.count) {
        NSArray *arr = [NSArray arrayWithContentsOfFile:@"/var/mobile/Library/Preferences/com.gavin.swapfix.apps.plist"];
        if (arr) out = [arr mutableCopy];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
    }];
    self.apps = out;
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.gavin.swapfix"];
    NSMutableSet *disk = [NSMutableSet setWithArray:([d arrayForKey:@"protect_bids"] ?: @[])];
    /* 异步加载期间用户可能已勾选：保留内存里的改动 */
    if (self.selected) [disk unionSet:self.selected];
    self.selected = disk;
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    self.query = searchText;
    [self reloadSpecifiers];
}

- (id)appValue:(PSSpecifier *)spec {
    return @([self.selected containsObject:[spec propertyForKey:@"bid"]]);
}

- (void)setAppValue:(id)value specifier:(PSSpecifier *)spec {
    NSString *bid = [spec propertyForKey:@"bid"];
    if (!bid.length) return;
    if ([value boolValue]) [self.selected addObject:bid];
    else [self.selected removeObject:bid];
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.gavin.swapfix"];
    NSArray *sorted = [[self.selected allObjects] sortedArrayUsingSelector:@selector(compare:)];
    [d setObject:sorted forKey:@"protect_bids"];
    [d synchronize];
    /* 双写文件：daemon 侧文件兜底路径同样能立刻看到 */
    [@{@"protect_bids": sorted,
       @"swap_gb": [d stringForKey:@"swap_gb"] ?: @"2",
       @"protect_mode": [d stringForKey:@"protect_mode"] ?: @"hybrid",
       @"swap_all_apps": @([d boolForKey:@"swap_all_apps"])}
     writeToFile:@"/var/mobile/swapfix.backup.json" atomically:YES];
}

- (NSArray *)specifiers {
    NSMutableArray *out = [NSMutableArray array];
    PSSpecifier *g = [PSSpecifier groupSpecifierWithName:@"勾选要保护的 App"];
    [g setProperty:@"已勾选的排在最上面。后台档位抬到 95，系统会先杀未勾选的 App。" forKey:@"footerText"];
    [out addObject:g];
    NSString *q = [self.query lowercaseString];
    NSMutableArray *sel = [NSMutableArray array];
    NSMutableArray *unsel = [NSMutableArray array];
    for (NSDictionary *a in self.apps) {
        NSString *name = a[@"name"] ?: a[@"bid"];
        NSString *bid = a[@"bid"] ?: @"";
        if (q.length &&
            ![[name lowercaseString] containsString:q] &&
            ![[bid lowercaseString] containsString:q]) continue;
        PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:name target:self
                                                          set:@selector(setAppValue:specifier:)
                                                          get:@selector(appValue:)
                                                       detail:nil cell:PSSwitchCell edit:nil];
        [s setProperty:bid forKey:@"bid"];
        if ([self.selected containsObject:bid]) [sel addObject:s];
        else [unsel addObject:s];
    }
    [out addObjectsFromArray:sel];
    [out addObjectsFromArray:unsel];
    Ivar iv = class_getInstanceVariable([PSListController class], "_specifiers");
    if (iv) object_setIvar(self, iv, out);
    return out;
}

@end
