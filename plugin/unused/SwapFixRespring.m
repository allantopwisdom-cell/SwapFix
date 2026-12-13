#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <spawn.h>
extern char **environ;

@interface PSListController : UIViewController
- (NSArray *)specifiers;
@end

@interface SwapFixRespringController : PSListController
@property (nonatomic, strong) UIButton *button;
@property (nonatomic, strong) UILabel *tip;
@end

@implementation SwapFixRespringController

- (NSArray *)specifiers { return @[]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"注销生效";
    self.button = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.button setTitle:@"注销（Respring）" forState:UIControlStateNormal];
    self.button.titleLabel.font = [UIFont boldSystemFontOfSize:20];
    if (@available(iOS 13.0, *)) {
        self.button.backgroundColor = [UIColor systemBlueColor];
        [self.button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    } else {
        self.button.backgroundColor = [UIColor blueColor];
        [self.button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    }
    self.button.layer.cornerRadius = 12;
    [self.button addTarget:self action:@selector(doRespring) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.button];

    self.tip = [[UILabel alloc] initWithFrame:CGRectZero];
    self.tip.numberOfLines = 0;
    self.tip.font = [UIFont systemFontOfSize:13];
    self.tip.textColor = [UIColor grayColor];
    self.tip.text = @"注销会重启桌面，让守护进程重新读取保护列表。swap 容量缩容需要重启手机。";
    [self.view addSubview:self.tip];

}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    self.button.frame = CGRectMake(24, h * 0.28, w - 48, 56);
    self.tip.frame = CGRectMake(24, h * 0.28 + 76, w - 48, 60);
    [self.view bringSubviewToFront:self.button];
    [self.view bringSubviewToFront:self.tip];
}

- (void)doRespring {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:@"com.gavin.swapfix"];
    [[NSFileManager defaultManager] createFileAtPath:@"/var/mobile/swapfix.respring"
                                            contents:[NSData data] attributes:nil];
    [d setObject:[NSString stringWithFormat:@"%.0f", [[NSDate date] timeIntervalSince1970]]
          forKey:@"respring_request"];
    [d synchronize];
}

@end
