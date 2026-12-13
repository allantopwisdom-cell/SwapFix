/* UIKit 最小桩：仅主机侧语法检查用 */
#ifndef SF_STUB_UIKIT_H
#define SF_STUB_UIKIT_H
#import <Foundation/Foundation.h>

typedef double CGFloat;
typedef struct { CGFloat x, y; } CGPoint;
typedef struct { CGFloat width, height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
static inline CGRect CGRectMake(CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    CGRect r; r.origin.x = x; r.origin.y = y; r.size.width = w; r.size.height = h; return r;
}
typedef struct { CGFloat a,b,c,d,tx,ty; } CGAffineTransform;
typedef signed char BOOL_;
typedef enum { NSTextAlignmentLeft = 0, NSTextAlignmentCenter = 1, NSTextAlignmentRight = 2 } NSTextAlignment;
typedef enum { UIButtonTypeSystem = 1 } UIButtonType;
typedef enum { UIControlStateNormal = 0 } UIControlState;
typedef enum { UIControlEventTouchUpInside = 1 << 6 } UIControlEvent;
typedef enum { UIAlertControllerStyleAlert = 1 } UIAlertControllerStyle;
typedef enum { UITableViewStylePlain = 0, UITableViewStyleGrouped = 1 } UITableViewStyle;
typedef enum { UIViewAutoresizingNone = 0 } UIViewAutoresizing;

@class UIWindow, UIColor, UIFont, CALayer;

@interface CALayer : NSObject
@property (nonatomic) CGFloat cornerRadius;
@end

@interface UIView : NSObject
- (instancetype)initWithFrame:(CGRect)f;
@property (nonatomic) CGRect frame;
@property (nonatomic) CGRect bounds;
@property (nonatomic, strong) UIColor *backgroundColor;
@property (nonatomic, strong) CALayer *layer;
- (void)addSubview:(UIView *)v;
- (void)bringSubviewToFront:(UIView *)v;
@end

@interface UIColor : NSObject
+ (UIColor *)grayColor;
+ (UIColor *)clearColor;
+ (UIColor *)whiteColor;
+ (UIColor *)blueColor;
+ (UIColor *)systemBlueColor;
@end

@interface UIFont : NSObject
+ (UIFont *)systemFontOfSize:(CGFloat)s;
+ (UIFont *)boldSystemFontOfSize:(CGFloat)s;
@end

@interface UILabel : UIView
@property (nonatomic, copy) NSString *text;
@property (nonatomic) NSInteger numberOfLines;
@property (nonatomic) NSTextAlignment textAlignment;
@property (nonatomic, strong) UIFont *font;
@property (nonatomic, strong) UIColor *textColor;
@end

@interface UIButton : UIView
+ (instancetype)buttonWithType:(UIButtonType)t;
- (void)setTitle:(NSString *)t forState:(UIControlState)s;
- (void)setTitleColor:(UIColor *)c forState:(UIControlState)s;
- (void)addTarget:(id)target action:(SEL)a forControlEvents:(UIControlEvent)e;
@property (nonatomic, strong) UILabel *titleLabel;
@end

@interface UITableView : UIView
@property (nonatomic, strong) UIView *tableHeaderView;
@property (nonatomic, strong) UIView *tableFooterView;
@end

@interface UIViewController : NSObject
@property (nonatomic, strong) UIView *view;
@property (nonatomic, copy) NSString *title;
- (void)viewDidLoad;
- (void)viewWillAppear:(BOOL)animated;
- (void)viewWillDisappear:(BOOL)animated;
- (void)viewDidLayoutSubviews;
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)a completion:(void (^)(void))c;
- (void)dismissViewControllerAnimated:(BOOL)a completion:(void (^)(void))c;
@end

@interface UIAlertController : UIViewController
+ (instancetype)alertControllerWithTitle:(NSString *)t message:(NSString *)m
                          preferredStyle:(UIAlertControllerStyle)s;
@end

@protocol UISearchBarDelegate <NSObject>
@optional
- (void)searchBar:(id)bar textDidChange:(NSString *)text;
@end

@interface UISearchBar : UIView
- (instancetype)initWithFrame:(CGRect)f;
@property (nonatomic, weak) id<UISearchBarDelegate> delegate;
@property (nonatomic, copy) NSString *placeholder;
@property (nonatomic, strong) UIView *tableHeaderView;
@end

@interface NSTimer : NSObject
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)i repeats:(BOOL)r block:(void (^)(NSTimer *t))b;
- (void)invalidate;
@end

@interface NSRunLoop : NSObject
+ (NSRunLoop *)mainRunLoop;
- (void)addTimer:(NSTimer *)t forMode:(NSString *)mode;
@end
extern NSString *const NSRunLoopCommonModes;

@interface UIApplication : NSObject
+ (UIApplication *)sharedApplication;
- (void)openURL:(id)url options:(id)o completionHandler:(void (^)(BOOL ok))h;
- (BOOL)openURL:(id)url;
@end
#endif
