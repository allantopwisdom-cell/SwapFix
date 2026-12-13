#ifndef SF_STUB_DISPATCH_H
#define SF_STUB_DISPATCH_H
#include <stdint.h>
typedef struct dispatch_queue_s *dispatch_queue_t;
typedef uint64_t dispatch_time_t;
#define QOS_CLASS_USER_INITIATED 0x19
#define NSEC_PER_SEC 1000000000ull
#define DISPATCH_TIME_NOW 0ull
dispatch_queue_t dispatch_get_main_queue(void);
dispatch_queue_t dispatch_get_global_queue(long pri, unsigned long flags);
void dispatch_async(dispatch_queue_t q, void (^block)(void));
dispatch_time_t dispatch_time(dispatch_time_t when, int64_t delta);
void dispatch_after(dispatch_time_t when, dispatch_queue_t q, void (^block)(void));
#endif
