#import "../plugin/Status.h"
#include <stdio.h>
#include <string.h>
int main(int argc,char **argv) {
    @autoreleasepool {
        BOOL json=argc==2 && !strcmp(argv[1],"--json");
        if (argc>2 || (argc==2 && !json && strcmp(argv[1],"--status"))) {
            fputs("usage: swapfix-status [--status|--json]\n",stderr);
            return 2;
        }
        NSDictionary *s=SF090Snapshot();
        if (json) {
            NSData *d=[NSJSONSerialization dataWithJSONObject:s options:0 error:NULL];
            if (!d || fwrite(d.bytes,1,d.length,stdout)!=d.length) return 1;
            putchar('\n');
        } else {
            puts("SwapFix Monitor 0.9.0 · 只读");
            for (NSArray *row in SF090Rows(s)) puts([row componentsJoinedByString:@"  "].UTF8String);
        }
        return s[@"swap"] ? 0:1;
    }
}
