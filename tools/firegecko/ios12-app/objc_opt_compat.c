// objc_opt_* for iOS 12.
//
// Code compiled for iOS 13 or later (Swift and Objective-C) calls these
// libobjc shortcuts instead of sending the message; iOS 12's libobjc doesn't
// have them (symbol check against the iOS 12.4 SDK). Linked into each binary
// built for iOS 13, these local copies send the plain message, as libobjc's
// own fallback does. Written in C, so that the compiler can't turn the
// messages back into objc_opt_* calls.

#include <objc/message.h>
#include <objc/objc.h>
#include <objc/runtime.h>

#define FIREGECKO_HIDDEN __attribute__((visibility("hidden")))

static SEL Selector(SEL* cache, const char* name) {
  // A benign race: every thread stores the same value.
  if (!*cache) {
    *cache = sel_registerName(name);
  }
  return *cache;
}

FIREGECKO_HIDDEN id objc_opt_self(id obj) { return obj; }

FIREGECKO_HIDDEN Class objc_opt_class(id obj) {
  static SEL sel;
  if (!obj) {
    return Nil;
  }
  return ((Class(*)(id, SEL))objc_msgSend)(obj, Selector(&sel, "class"));
}

FIREGECKO_HIDDEN BOOL objc_opt_isKindOfClass(id obj, Class cls) {
  static SEL sel;
  if (!obj) {
    return NO;
  }
  return ((BOOL(*)(id, SEL, Class))objc_msgSend)(
      obj, Selector(&sel, "isKindOfClass:"), cls);
}

FIREGECKO_HIDDEN BOOL objc_opt_respondsToSelector(id obj, SEL aSelector) {
  static SEL sel;
  if (!obj) {
    return NO;
  }
  return ((BOOL(*)(id, SEL, SEL))objc_msgSend)(
      obj, Selector(&sel, "respondsToSelector:"), aSelector);
}

// Returns +1, like +new.
FIREGECKO_HIDDEN id objc_opt_new(Class cls) {
  static SEL sel;
  if (!cls) {
    return nil;
  }
  return ((id(*)(id, SEL))objc_msgSend)((id)cls, Selector(&sel, "new"));
}
