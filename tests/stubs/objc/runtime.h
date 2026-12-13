#ifndef SF_STUB_OBJC_RUNTIME_H
#define SF_STUB_OBJC_RUNTIME_H
typedef struct objc_ivar *Ivar;
Ivar class_getInstanceVariable(Class cls, const char *name);
void object_setIvar(id obj, Ivar ivar, id value);
id objc_getClass(const char *name);
#endif
