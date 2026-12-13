#ifndef SF_STUB_COREFOUNDATION_H
#define SF_STUB_COREFOUNDATION_H
#include <stdint.h>
typedef const struct __CFString *CFStringRef;
typedef const void *CFPropertyListRef;
typedef const struct __CFAllocator *CFAllocatorRef;
extern const CFStringRef kCFPreferencesAnyHost;
extern const CFStringRef kCFPreferencesCurrentHost;
#define CFSTR(s) ((CFStringRef)__builtin___CFStringMakeConstantString(s))
CFPropertyListRef CFPreferencesCopyValue(CFStringRef key, CFStringRef app, CFStringRef user, CFStringRef host);
void CFPreferencesSetValue(CFStringRef key, CFPropertyListRef val, CFStringRef app, CFStringRef user, CFStringRef host);
void CFPreferencesAppSynchronize(CFStringRef app);
#endif
