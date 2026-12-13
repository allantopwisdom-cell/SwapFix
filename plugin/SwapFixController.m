// Adapted from SwapFix 0.9.0. Use a unique class and a visible-only timer.
#import <UIKit/UIKit.h>
#import "Status.h"
@interface PSViewController : UIViewController
@end
@interface SF090Controller : PSViewController
@end
@interface SF090Panel : UITableViewController
@property (nonatomic,strong) NSTimer *refreshTimer;
@property (nonatomic,copy) NSArray<NSArray<NSString *> *> *rows;
@end
@implementation SF090Controller
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@"SwapFix Monitor";
    SF090Panel *panel=[[SF090Panel alloc] initWithStyle:UITableViewStyleInsetGrouped];
    [self addChildViewController:panel];
    panel.view.frame=self.view.bounds;
    panel.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:panel.view];
    [panel didMoveToParentViewController:self];
}
@end
@implementation SF090Panel
- (void)updateSwapHeader {
    self.rows=SF090Rows(SF090Snapshot());
    [self.tableView reloadData];
    [self.refreshControl endRefreshing];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.refreshControl=[UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(updateSwapHeader) forControlEvents:UIControlEventValueChanged];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self updateSwapHeader];
    [self.refreshTimer invalidate];
    __weak SF090Panel *weakSelf=self;
    self.refreshTimer=[NSTimer scheduledTimerWithTimeInterval:10 repeats:YES block:^(NSTimer *timer) {
        SF090Panel *panel=weakSelf;
        if (!panel) { [timer invalidate]; return; }
        if (panel.view.window && UIApplication.sharedApplication.applicationState==UIApplicationStateActive &&
            !panel.tableView.dragging && !panel.tableView.decelerating) [panel updateSwapHeader];
    }];
    self.refreshTimer.tolerance=1;
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.refreshTimer invalidate];
    self.refreshTimer=nil;
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return self.rows.count;
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return @"运行状态 · 只读";
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return @"下拉手动刷新，页面可见时每 10 秒自动更新。RH6 回执与系统读数的采样时间可能不同。\n\nSwapFix 0.9.0 监测版 · 原作 Gavin小明\n免费插件，任何人不得收费";
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.text=self.rows[index.row][0];
    cell.detailTextLabel.text=self.rows[index.row][1];
    cell.detailTextLabel.numberOfLines=0;
    cell.selectionStyle=UITableViewCellSelectionStyleNone;
    return cell;
}
@end
