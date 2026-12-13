#ifndef SF_STUB_SYSCTL_H
#define SF_STUB_SYSCTL_H
#include <stddef.h>
int sysctlbyname(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen);
#endif
