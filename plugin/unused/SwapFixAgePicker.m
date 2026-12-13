#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

@interface PSListController : UIViewController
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

@interface SwapFixAgePicker : PSListController
@end

@implementation SwapFixAgePicker

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"交换积极度";
    [self reloadSpecifiers];
}

- (id)ageValue:(PSSpecifier *)spec {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.gavin.swapfix"];
    NSInteger cur = [[d stringForKey:@"swap_ripe_age"] integerValue];
    if (cur <= 0) cur = 60;
    return @(cur == [[spec propertyForKey:@"age"] integerValue]);
}

- (void)setAgeValue:(id)value specifier:(PSSpecifier *)spec {
    if (![value boolValue]) return;
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.gavin.swapfix"];
    [d setObject:[[spec propertyForKey:@"age"] stringValue] forKey:@"swap_ripe_age"];
    [d synchronize];
    [self reloadSpecifiers];
}

- (NSArray *)specifiers {
    NSMutableArray *out = [NSMutableArray array];
    PSSpecifier *g = [PSSpecifier groupSpecifierWithName:@"选择交换积极度"];
    [g setProperty:@"非常积极=60秒，积极=5分钟，标准=48小时。越积极后台越稳，但闪存写入越多。" forKey:@"footerText"];
    [out addObject:g];
    NSArray *titles = @[@"非常积极（60 秒）", @"积极（5 分钟）", @"标准（48 小时）"];
    NSArray *ages = @[@60, @300, @172800];
    for (NSInteger i = 0; i < titles.count; i++) {
        PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:titles[i] target:self
                                                          set:@selector(setAgeValue:specifier:)
                                                          get:@selector(ageValue:)
                                                       detail:nil cell:6 edit:nil];
        [s setProperty:ages[i] forKey:@"age"];
        [out addObject:s];
    }
    Ivar iv = class_getInstanceVariable([PSListController class], "_specifiers");
    if (iv) object_setIvar(self, iv, out);
    return out;
}

@end
