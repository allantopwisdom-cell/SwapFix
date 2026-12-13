#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <math.h>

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

@interface SwapFixCapacityPicker : PSListController
@end

@implementation SwapFixCapacityPicker

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"swap 容量";
    [self reloadSpecifiers];
}

- (id)capValue:(PSSpecifier *)spec {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.gavin.swapfix"];
    double cur = [[d stringForKey:@"swap_gb"] doubleValue];
    if (cur < 0.625 || cur > 4) cur = 2;
    double v = [[spec propertyForKey:@"gb"] doubleValue];
    return @(fabs(cur - v) < 0.01);
}

- (void)setCapValue:(id)value specifier:(PSSpecifier *)spec {
    if (![value boolValue]) return;
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.gavin.swapfix"];
    double v = [[spec propertyForKey:@"gb"] doubleValue];
    [d setObject:[NSString stringWithFormat:@"%g", v] forKey:@"swap_gb"];
    [d synchronize];
    [self reloadSpecifiers];
}

- (NSArray *)specifiers {
    NSMutableArray *out = [NSMutableArray array];
    PSSpecifier *g = [PSSpecifier groupSpecifierWithName:@"选择容量（每个文件 128MB）"];
    [g setProperty:@"640MB=5 个文件（iPhone 原生上限），1GB=8 个，2GB=16 个，3GB=24 个，4GB=32 个。缩容需要重启手机才会释放已有文件。" forKey:@"footerText"];
    [out addObject:g];
    NSArray *titles = @[@"640 MB（5 个文件，原生上限）", @"1 GB（8 个文件）",
                        @"2 GB（16 个文件）", @"3 GB（24 个文件）",
                        @"4 GB（32 个文件）"];
    NSArray *values = @[@0.625, @1, @2, @3, @4];
    for (NSUInteger i = 0; i < values.count; i++) {
        PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:titles[i] target:self
                                                          set:@selector(setCapValue:specifier:)
                                                          get:@selector(capValue:)
                                                       detail:nil cell:6 edit:nil];
        [s setProperty:values[i] forKey:@"gb"];
        [out addObject:s];
    }
    Ivar iv = class_getInstanceVariable([PSListController class], "_specifiers");
    if (iv) object_setIvar(self, iv, out);
    return out;
}

@end
