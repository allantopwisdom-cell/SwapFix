/* Foundation 最小桩：仅用于主机侧 clang -fsyntax-only 语法检查，不参与设备构建 */
#ifndef SF_STUB_FOUNDATION_H
#define SF_STUB_FOUNDATION_H
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>

typedef signed char BOOL;
typedef struct objc_class *Class;
typedef struct objc_selector *SEL;
#ifndef YES
#define YES ((BOOL)1)
#define NO  ((BOOL)0)
#ifndef nil
#define nil ((id)0)
#endif
#endif

typedef long NSInteger;
typedef unsigned long NSUInteger;
typedef double NSTimeInterval;
typedef struct { NSUInteger location; NSUInteger length; } NSRange;
typedef enum { NSOrderedAscending = -1, NSOrderedSame = 0, NSOrderedDescending = 1 } NSComparisonResult;
#define NSNotFound ((NSInteger)0x7fffffffffffffffL)

typedef struct {
    unsigned long state;
    id __unsafe_unretained *itemsPtr;
    unsigned long *mutationsPtr;
    unsigned long extra[5];
} NSFastEnumerationState;

@class NSString, NSArray;
@protocol NSObject
@end

@interface NSObject
+ (instancetype)alloc;
+ (Class)class;
- (instancetype)init;
- (BOOL)isKindOfClass:(Class)c;
- (BOOL)respondsToSelector:(SEL)s;
- (id)performSelector:(SEL)s;
- (id)performSelector:(SEL)s withObject:(id)o;
- (id)copy;
- (id)mutableCopy;
@end

@interface NSString : NSObject
+ (instancetype)stringWithUTF8String:(const char *)s;
+ (instancetype)stringWithFormat:(NSString *)fmt, ...;
- (instancetype)initWithFormat:(NSString *)fmt arguments:(va_list)ap;
- (const char *)UTF8String;
- (NSUInteger)length;
- (NSRange)rangeOfString:(NSString *)s;
- (NSString *)substringToIndex:(NSUInteger)i;
- (NSString *)stringByAppendingString:(NSString *)s;
- (NSString *)stringByAppendingPathComponent:(NSString *)s;
- (NSString *)stringByDeletingLastPathComponent;
- (NSString *)stringByDeletingPathExtension;
- (NSString *)lastPathComponent;
- (BOOL)containsString:(NSString *)s;
- (BOOL)hasPrefix:(NSString *)s;
- (NSString *)lowercaseString;
- (NSArray *)componentsSeparatedByString:(NSString *)sep;
- (NSString *)description;
- (double)doubleValue;
- (BOOL)boolValue;
- (NSInteger)integerValue;
- (NSString *)stringValue;
- (BOOL)isEqualToString:(NSString *)s;
- (NSComparisonResult)compare:(NSString *)s;
- (NSComparisonResult)localizedCaseInsensitiveCompare:(NSString *)s;
@end

@interface NSMutableString : NSString
+ (instancetype)string;
- (void)appendString:(NSString *)s;
- (void)appendFormat:(NSString *)fmt, ...;
@end

@interface NSNumber : NSObject
+ (NSNumber *)numberWithInt:(int)v;
+ (NSNumber *)numberWithLong:(long)v;
+ (NSNumber *)numberWithDouble:(double)v;
+ (NSNumber *)numberWithBool:(BOOL)v;
+ (NSNumber *)numberWithUnsignedInt:(unsigned)v;
+ (NSNumber *)numberWithUnsignedLongLong:(unsigned long long)v;
+ (NSNumber *)numberWithUnsignedLong:(unsigned long)v;
- (unsigned long long)unsignedLongLongValue;
- (int)intValue;
- (long)longValue;
- (double)doubleValue;
- (BOOL)boolValue;
- (NSString *)stringValue;
- (NSString *)description;
@end

@interface NSArray : NSObject
+ (instancetype)arrayWithObjects:(const id [])objects count:(NSUInteger)cnt;
- (NSUInteger)count;
- (id)objectAtIndex:(NSUInteger)i;
- (id)objectAtIndexedSubscript:(NSUInteger)i;
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
                                  objects:(id __unsafe_unretained [])buffer
                                    count:(NSUInteger)len;
+ (instancetype)arrayWithContentsOfFile:(NSString *)path;
- (id)sortedArrayUsingSelector:(SEL)sel;
- (void)sortUsingComparator:(NSComparisonResult (^)(id a, id b))blk;
@end

@interface NSMutableArray : NSArray
+ (instancetype)array;
+ (instancetype)arrayWithObjects:(id)first, ...;
- (void)addObject:(id)o;
- (void)addObjectsFromArray:(NSArray *)a;
- (void)insertObject:(id)o atIndex:(NSUInteger)i;
@end

@interface NSDictionary : NSObject
+ (instancetype)dictionaryWithContentsOfFile:(NSString *)path;
+ (instancetype)dictionaryWithObjects:(const id [])objects forKeys:(const id [])keys count:(NSUInteger)cnt;
- (NSUInteger)count;
- (id)objectForKey:(id)k;
- (id)objectForKeyedSubscript:(id)k;
- (NSArray *)allKeys;
- (BOOL)isEqualToDictionary:(NSDictionary *)d;
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)atom;
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
                                  objects:(id __unsafe_unretained [])buffer
                                    count:(NSUInteger)len;
@end

@interface NSMutableDictionary : NSDictionary
+ (instancetype)dictionary;
- (void)setObject:(id)o forKey:(id)k;
- (void)setObject:(id)o forKeyedSubscript:(id)k;
- (void)addEntriesFromDictionary:(NSDictionary *)d;
- (void)removeObjectForKey:(id)k;
- (void)removeAllObjects;
@end

@interface NSSet : NSObject
+ (instancetype)setWithArray:(NSArray *)a;
- (BOOL)containsObject:(id)o;
- (NSUInteger)count;
- (NSArray *)allObjects;
@end

@interface NSMutableSet : NSSet
+ (instancetype)set;
- (void)addObject:(id)o;
- (void)removeObject:(id)o;
- (void)unionSet:(NSSet *)s;
@end

@interface NSData : NSObject
+ (instancetype)dataWithContentsOfFile:(NSString *)path;
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)atom;
- (NSUInteger)length;
- (BOOL)isEqualToData:(NSData *)d;
+ (instancetype)data;
@end

@interface NSDate : NSObject
+ (instancetype)date;
+ (instancetype)dateWithTimeIntervalSince1970:(NSTimeInterval)t;
- (NSTimeInterval)timeIntervalSince1970;
@end

@interface NSError : NSObject
@end

@interface NSLock : NSObject
- (void)lock;
- (void)unlock;
@end

@interface NSJSONSerialization : NSObject
+ (NSData *)dataWithJSONObject:(id)obj options:(NSUInteger)o error:(NSError **)e;
+ (id)JSONObjectWithData:(NSData *)d options:(NSUInteger)o error:(NSError **)e;
@end

@interface NSFileManager : NSObject
+ (NSFileManager *)defaultManager;
- (BOOL)fileExistsAtPath:(NSString *)p;
- (BOOL)fileExistsAtPath:(NSString *)p isDirectory:(BOOL *)isDir;
- (BOOL)createDirectoryAtPath:(NSString *)p withIntermediateDirectories:(BOOL)i
                    attributes:(NSDictionary *)a error:(NSError **)e;
- (BOOL)removeItemAtPath:(NSString *)p error:(NSError **)e;
- (BOOL)createFileAtPath:(NSString *)p contents:(NSData *)c attributes:(NSDictionary *)a;
@end

@interface NSUserDefaults : NSObject
- (instancetype)initWithSuiteName:(NSString *)s;
- (id)objectForKey:(NSString *)k;
- (void)setObject:(id)v forKey:(NSString *)k;
- (void)setBool:(BOOL)v forKey:(NSString *)k;
- (BOOL)boolForKey:(NSString *)k;
- (NSString *)stringForKey:(NSString *)k;
- (NSArray *)arrayForKey:(NSString *)k;
- (BOOL)synchronize;
@end

@interface NSURL : NSObject
+ (instancetype)URLWithString:(NSString *)s;
@property (nonatomic, readonly) NSString *path;
@end
extern NSString *const NSFileModificationDate;
id NSClassFromString(NSString *name);
@interface NSException : NSObject
@end

/* ARC 桥接宏（真实 Foundation 里由 CF 头提供） */
#define CFBridgingRelease(x) ((__bridge_transfer id)(x))
#define CFBridgingRetain(x)  ((__bridge_retained void *)(x))
#endif
