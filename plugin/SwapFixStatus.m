// Adapted from gavin's SwapFixController / SwapFixStatus 0.9.0.
// Use one shared snapshot for the Settings page and the command line.
#import "Status.h"
#include <math.h>
#ifndef SF_HOST_TEST
#include <sys/sysctl.h>
#include <sys/utsname.h>
#include <roothide.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#endif

NSDictionary *SF090Swap(SF090Usage u, size_t len) {
    if (len < 24 || u.used > u.total || u.avail > u.total) return nil;
    NSMutableDictionary *sw = [@{@"total":@(u.total), @"used":@(u.used), @"free":@(u.avail)} mutableCopy];
    if (u.total) sw[@"percent"]=@(100.0*u.used/u.total);
    if (len>=sizeof(u) && (u.encrypted==0 || u.encrypted==1))
        sw[@"encrypted"]=u.encrypted ? @YES : @NO;
    return sw;
}
NSDictionary *SF090Receipt(NSDictionary *report, NSTimeInterval now) {
    if (![report isKindOfClass:NSDictionary.class] || ![report[@"build"] isEqual:@"RH6"]) return nil;
    NSMutableDictionary *out=[NSMutableDictionary dictionary];
    for (NSString *key in @[@"selected",@"confirmed",@"pending",@"error",@"ts"]) {
        id n=report[key];
        if (![n isKindOfClass:NSNumber.class] || !isfinite([n doubleValue]) ||
            [n doubleValue]<0 || [n doubleValue]!=[n longLongValue]) return nil;
        out[key]=n;
    }
    if ([out[@"selected"] doubleValue]>3 || [out[@"confirmed"] doubleValue]>3 ||
        [out[@"pending"] doubleValue]+[out[@"confirmed"] doubleValue]>3) return nil;
    double age=now-[out[@"ts"] doubleValue];
    if (age<0 || age>180) return @{@"fresh":@NO};
    out[@"age"]=@((long long)age);
    out[@"fresh"]=@YES;
    return out;
}
#ifndef SF_HOST_TEST
// Optional RH6 heartbeat, never read app names, private journals or preferences.
static NSDictionary *readReceipt(void) {
    NSString *path=jbroot(@"/var/lib/swapfix071/status.plist");
    if (!path.length) return nil;
    int fd=open(path.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);
    if (fd<0) return nil;
    struct stat s;
    if (fstat(fd,&s) || !S_ISREG(s.st_mode) || s.st_uid!=0 || s.st_size<1 ||
        s.st_size>16384 || s.st_nlink!=1 || (s.st_mode&0022)) { close(fd); return nil; }
    NSMutableData *data=[NSMutableData dataWithLength:(NSUInteger)s.st_size];
    size_t off=0;
    while (off<data.length) {
        ssize_t n=read(fd,(uint8_t *)data.mutableBytes+off,data.length-off);
        if (n<0 && errno==EINTR) continue;
        if (n<=0) break;
        off+=(size_t)n;
    }
    close(fd);
    if (off!=data.length) return nil;
    return [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
}
#endif
NSDictionary *SF090Snapshot(void) {
    double now=NSDate.date.timeIntervalSince1970;
    NSString *machine=nil,*build=nil;
    SF090Usage u={0};
    size_t len=sizeof(u);
    NSNumber *whole=nil;
    NSDictionary *receipt=nil;
#ifdef SF_HOST_TEST
    machine=@"iPhone15,3"; build=@"20F66";
    u=(SF090Usage){268435456,131596288,136839168,16384,1};
    whole=@NO;
#else
    struct utsname name={0};
    if (!uname(&name)) machine=[NSString stringWithUTF8String:name.machine];
    char os[64]={0}; size_t n=sizeof(os)-1;
    if (!sysctlbyname("kern.osversion",os,&n,NULL,0)) build=[NSString stringWithUTF8String:os];
    if (sysctlbyname("vm.swapusage",&u,&len,NULL,0)!=0) len=0;
    uint32_t v=0; n=sizeof(v);
    if (!sysctlbyname("kern.memorystatus_swap_all_apps",&v,&n,NULL,0) && n==sizeof(v) && v<=1)
        whole=v ? @YES:@NO;
    receipt=SF090Receipt(readReceipt(),now);
#endif
    NSMutableDictionary *report=[@{@"version":@"0.9.0~monitor1",@"ts":@((long long)now),
        @"machine":machine ?: @"?",@"build":build ?: @"?",
        @"target":([machine isEqual:@"iPhone15,3"] && [build isEqual:@"20F66"]) ? @YES : @NO} mutableCopy];
    report[@"swap"]=SF090Swap(u,len);
    report[@"wholeApp"]=whole;
    report[@"rh6"]=receipt;
    return report;
}
NSArray<NSArray<NSString *> *> *SF090Rows(NSDictionary *s) {
    NSDictionary *sw=s[@"swap"], *r=s[@"rh6"];
    NSMutableArray *rows=[NSMutableArray array];
    NSString *target=[s[@"target"] boolValue]?@"目标匹配":@"目标未匹配";
    [rows addObject:@[@"设备",[NSString stringWithFormat:@"%@ · %@ · %@",s[@"machine"],s[@"build"],target]]];
    if (sw) {
        double used=[sw[@"used"] doubleValue]/1048576.0,total=[sw[@"total"] doubleValue]/1048576.0;
        NSString *usage=total ? [NSString stringWithFormat:@"已用 %.2f / 已分配 %.2f MiB（%.1f%%）",used,total,used*100.0/total] : @"当前已分配 0 MiB";
        [rows addObject:@[@"Swap",usage]];
        [rows addObject:@[@"剩余空间",[NSString stringWithFormat:@"%.2f MiB",[sw[@"free"] doubleValue]/1048576.0]]];
        [rows addObject:@[@"加密状态",sw[@"encrypted"] ? ([sw[@"encrypted"] boolValue]?@"已加密":@"未加密") : @"未提供"]];
    } else [rows addObject:@[@"Swap",@"系统未提供有效数据"]];
    [rows addObject:@[@"整 App 换出",s[@"wholeApp"] ? ([s[@"wholeApp"] boolValue]?@"系统已开启":@"系统已关闭") : @"未提供"]];
    NSString *summary=@"未读取到可用回执，可独立监测 Swap";
    if (r) summary=[r[@"fresh"] boolValue] ? [NSString stringWithFormat:@"已选 %@ · 确认 %@ · 待复核 %@\n错误码 %@ · %@ 秒前",
        r[@"selected"],r[@"confirmed"],r[@"pending"],r[@"error"],r[@"age"]] : @"回执已过期或时间异常";
    [rows addObject:@[@"RH6 服务回执",summary]];
    NSDateFormatter *fmt=[NSDateFormatter new]; fmt.dateFormat=@"MM-dd HH:mm:ss";
    [rows addObject:@[@"采样时间",[fmt stringFromDate:[NSDate dateWithTimeIntervalSince1970:[s[@"ts"] doubleValue]]]]];
    return rows;
}
