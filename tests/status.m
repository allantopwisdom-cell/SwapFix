#import "../plugin/Status.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    @autoreleasepool {
        SF090Usage u={268435456,131596288,136839168,16384,1};
        assert(!SF090Swap(u,23));
        assert(SF090Swap(u,24) && !SF090Swap(u,24)[@"encrypted"]);
        NSDictionary *snap=SF090Snapshot();
        assert([snap[@"target"] boolValue] && !snap[@"rh6"]);
        assert([SF090Rows(snap)[1][1] containsString:@"130.50"]);
        assert([SF090Rows(snap)[2][1] containsString:@"125.50"]);
        assert([SF090Rows(snap)[3][1] isEqual:@"已加密"]);
        u.used=u.total+1; assert(!SF090Swap(u,sizeof(u)));
        u=(SF090Usage){0}; assert(!SF090Swap(u,sizeof(u))[@"percent"]);
        assert(!SF090Receipt(nil,1000));
        NSMutableDictionary *r=[@{@"build":@"RH6",@"selected":@3,@"confirmed":@1,@"pending":@0,
            @"error":@0,@"ts":@1000,@"ignored":@"private"} mutableCopy];
        assert(!SF090Receipt(r,1001)[@"ignored"]);
        assert([SF090Receipt(r,1180)[@"fresh"] boolValue]);
        assert(![SF090Receipt(r,1181)[@"fresh"] boolValue]);
        assert(![SF090Receipt(r,999)[@"fresh"] boolValue]);
        r[@"pending"]=@3; assert(!SF090Receipt(r,1020));
        r[@"pending"]=@"0"; assert(!SF090Receipt(r,1020));
        r[@"pending"]=@0; r[@"build"]=@"old"; assert(!SF090Receipt(r,1020));
        puts("SwapFix Monitor: read-only swap/receipt tests passed");
    }
}
