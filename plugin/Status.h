#import <Foundation/Foundation.h>
#include <stdint.h>
typedef struct {
    uint64_t total, avail, used;
    uint32_t pagesize;
    int32_t encrypted;
} SF090Usage;
NSDictionary *SF090Swap(SF090Usage u, size_t len);
NSDictionary *SF090Receipt(NSDictionary *report, NSTimeInterval now);
NSDictionary *SF090Snapshot(void);
NSArray<NSArray<NSString *> *> *SF090Rows(NSDictionary *sample);
