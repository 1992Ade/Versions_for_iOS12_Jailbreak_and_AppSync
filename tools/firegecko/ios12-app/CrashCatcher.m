// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

#import "CrashCatcher.h"

#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <execinfo.h>
#import <signal.h>
#import <sys/ucontext.h>
#if defined(__arm64__)
#import <mach/arm/thread_status.h>
#endif
#import <fcntl.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <objc/objc-exception.h>
#import <sys/stat.h>
#import <unistd.h>

// Files (in each report directory):
//   breadcrumbs.txt         steps of the current run
//   breadcrumbs-previous.txt steps of the previous run
//   exception.txt           last exception thrown in the current run
//   FireGeckoCrash-last.txt last report shown
static NSString *gDirectory;          // Caches/FireGeckoCrash
static NSString *gPublicDirectory;    // /var/mobile/Documents/FireGecko (unsandboxed)
static int gBreadcrumbFD = -1;
static int gPublicBreadcrumbFD = -1;
static objc_exception_preprocessor gPreviousPreprocessor;
static NSUncaughtExceptionHandler *gPreviousUncaughtHandler;
static NSString *const kCleanExit = @"=== clean exit ===";

static NSString *ImageUUID(const struct mach_header *header) {
  if (!header) return @"?";
  const uint8_t *cursor = (const uint8_t *)header + sizeof(struct mach_header_64);
  for (uint32_t i = 0; i < header->ncmds; i++) {
    const struct load_command *command = (const struct load_command *)cursor;
    if (command->cmd == LC_UUID) {
      const uint8_t *u = ((const struct uuid_command *)command)->uuid;
      return [NSString stringWithFormat:@"%02X%02X%02X%02X", u[0], u[1], u[2], u[3]];
    }
    cursor += command->cmdsize;
  }
  return @"?";
}

/// "XUL + 0x58c3a54 (4C4C444D) symbol" for each return address.
static NSString *DescribeStack(NSArray<NSNumber *> *addresses) {
  NSMutableString *text = [NSMutableString string];
  NSUInteger index = 0;
  for (NSNumber *number in addresses) {
    uintptr_t address = number.unsignedLongValue;
    Dl_info info = {0};
    if (dladdr((const void *)address, &info) && info.dli_fbase) {
      const char *slash = info.dli_fname ? strrchr(info.dli_fname, '/') : NULL;
      NSString *image = @(slash ? slash + 1 : (info.dli_fname ?: "?"));
      [text appendFormat:@"%2lu  %@ + %lu (0x%lx, %@)", (unsigned long)index, image,
                         (unsigned long)(address - (uintptr_t)info.dli_fbase),
                         (unsigned long)(address - (uintptr_t)info.dli_fbase),
                         ImageUUID((const struct mach_header *)info.dli_fbase)];
      if (info.dli_sname) {
        [text appendFormat:@"  %s + %lu", info.dli_sname,
                           (unsigned long)(address - (uintptr_t)info.dli_saddr)];
      }
      [text appendString:@"\n"];
    } else {
      [text appendFormat:@"%2lu  0x%lx\n", (unsigned long)index, (unsigned long)address];
    }
    index++;
  }
  return text;
}

static void WriteFile(NSString *name, NSString *text) {
  NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
  for (NSString *directory in @[ gDirectory ?: @"", gPublicDirectory ?: @"" ]) {
    if (directory.length == 0) continue;
    [data writeToFile:[directory stringByAppendingPathComponent:name] atomically:NO];
  }
}

static NSString *ReadFile(NSString *name) {
  if (!gDirectory) return nil;
  return [NSString stringWithContentsOfFile:[gDirectory stringByAppendingPathComponent:name]
                                   encoding:NSUTF8StringEncoding
                                      error:nil];
}

static NSString *Header(void) {
  NSDictionary *info = NSBundle.mainBundle.infoDictionary;
  return [NSString stringWithFormat:@"FireGecko %@ (%@) · %@ · iOS %@\napp UUID %@",
                                    info[@"CFBundleShortVersionString"] ?: @"?",
                                    info[@"CFBundleVersion"] ?: @"?",
                                    NSBundle.mainBundle.bundleIdentifier ?: @"?",
                                    UIDevice.currentDevice.systemVersion,
                                    ImageUUID(_dyld_get_image_header(0))];
}

static NSString *ExceptionText(NSException *exception, NSString *kind) {
  NSMutableString *text = [NSMutableString string];
  [text appendFormat:@"%@\n%@ at %@\n", Header(), kind, [NSDate date]];
  [text appendFormat:@"name: %@\nreason: %@\n", exception.name, exception.reason];
  if (exception.userInfo.count) [text appendFormat:@"userInfo: %@\n", exception.userInfo];
  [text appendString:@"stack:\n"];
  [text appendString:DescribeStack(exception.callStackReturnAddresses)];
  return text;
}

// Called for every exception thrown, caught later or not: its stack is still
// the thrower's here (unlike in the uncaught handler on some paths).
static id Preprocess(id object) {
  @try {
    if ([object isKindOfClass:[NSException class]]) {
      NSException *exception = object;
      NSArray *addresses = exception.callStackReturnAddresses;
      if (addresses.count == 0) addresses = [NSThread callStackReturnAddresses];
      NSMutableString *text = [NSMutableString string];
      [text appendFormat:@"%@\nexception thrown at %@ (thread %@)\n", Header(), [NSDate date],
                         NSThread.isMainThread ? @"main" : @"other"];
      [text appendFormat:@"name: %@\nreason: %@\n", exception.name, exception.reason];
      [text appendString:@"stack:\n"];
      [text appendString:DescribeStack(addresses)];
      WriteFile(@"exception.txt", text);
      FGBreadcrumb([NSString stringWithFormat:@"exception %@: %@", exception.name,
                                              [exception.reason substringToIndex:MIN(exception.reason.length, 200u)]]);
    }
  } @catch (__unused id ignored) {
  }
  return gPreviousPreprocessor ? gPreviousPreprocessor(object) : object;
}

static void UncaughtHandler(NSException *exception) {
  @try {
    WriteFile(@"exception.txt", ExceptionText(exception, @"UNCAUGHT exception"));
    FGBreadcrumb(@"uncaught exception: the app stops");
  } @catch (__unused id ignored) {
  }
  if (gPreviousUncaughtHandler) gPreviousUncaughtHandler(exception);
}

// Native crashes (bad access, abort, Swift traps): the signal, the faulting
// address, pc / lr as image + offset, and the stack, written straight to the
// breadcrumb files, then the previous handler (Gecko's, the system's) runs.
static const int kSignals[] = {SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGABRT, SIGTRAP};
static struct sigaction gPreviousActions[NSIG];

static void WriteRaw(const char *text) {
  size_t length = strlen(text);
  if (gBreadcrumbFD >= 0) write(gBreadcrumbFD, text, length);
  if (gPublicBreadcrumbFD >= 0) write(gPublicBreadcrumbFD, text, length);
}

static void WriteAddress(const char *label, uintptr_t address) {
  char line[400];
  Dl_info info = {0};
  if (address && dladdr((const void *)address, &info) && info.dli_fbase) {
    const char *slash = info.dli_fname ? strrchr(info.dli_fname, '/') : NULL;
    snprintf(line, sizeof line, "%s 0x%lx = %s + 0x%lx%s%s\n", label, (unsigned long)address,
             slash ? slash + 1 : (info.dli_fname ?: "?"),
             (unsigned long)(address - (uintptr_t)info.dli_fbase),
             info.dli_sname ? "  " : "", info.dli_sname ?: "");
  } else {
    snprintf(line, sizeof line, "%s 0x%lx\n", label, (unsigned long)address);
  }
  WriteRaw(line);
}

static void SignalHandler(int signal, siginfo_t *info, void *context) {
  char line[200];
  snprintf(line, sizeof line, "=== signal %d (%s), address %p: the app stops ===\n", signal,
           strsignal(signal), info ? info->si_addr : NULL);
  WriteRaw(line);
#if defined(__arm64__)
  if (context) {
    _STRUCT_MCONTEXT64 *mcontext = ((ucontext_t *)context)->uc_mcontext;
    WriteAddress("pc", (uintptr_t)arm_thread_state64_get_pc(mcontext->__ss));
    WriteAddress("lr", (uintptr_t)arm_thread_state64_get_lr(mcontext->__ss));
  }
#endif
  void *frames[64];
  int count = backtrace(frames, 64);
  for (int i = 0; i < count; i++) {
    char label[16];
    snprintf(label, sizeof label, "#%d", i);
    WriteAddress(label, (uintptr_t)frames[i]);
  }
  WriteRaw("=== end of signal ===\n");
  // The previous handler, or the default one (the system's crash report).
  sigaction(signal, &gPreviousActions[signal], NULL);
  raise(signal);
}

static void InstallSignalHandlers(void) {
  static char alternateStack[64 * 1024];
  stack_t stack = {.ss_sp = alternateStack, .ss_size = sizeof alternateStack, .ss_flags = 0};
  sigaltstack(&stack, NULL);
  struct sigaction action = {0};
  action.sa_sigaction = SignalHandler;
  action.sa_flags = SA_SIGINFO | SA_ONSTACK;
  sigemptyset(&action.sa_mask);
  for (size_t i = 0; i < sizeof kSignals / sizeof kSignals[0]; i++) {
    sigaction(kSignals[i], &action, &gPreviousActions[kSignals[i]]);
  }
}

/// Load address and UUID of the app's own images, to read offsets later.
static void RecordImages(void) {
  for (uint32_t i = 0; i < _dyld_image_count(); i++) {
    const char *name = _dyld_get_image_name(i);
    if (!name || !strstr(name, ".app/")) continue;
    const char *slash = strrchr(name, '/');
    const struct mach_header *header = _dyld_get_image_header(i);
    FGBreadcrumb([NSString stringWithFormat:@"image %s at %p (%@)", slash ? slash + 1 : name, header,
                                            ImageUUID(header)]);
  }
}

static int OpenAppend(NSString *path) {
  return open(path.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND, 0644);
}

void FGCrashCatcherInstall(void) {
  NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
  gDirectory = [caches stringByAppendingPathComponent:@"FireGeckoCrash"];
  [NSFileManager.defaultManager createDirectoryAtPath:gDirectory withIntermediateDirectories:YES attributes:nil error:nil];
  // Without a sandbox (jailbreak), also in a folder Filza shows at once.
  NSString *publicDirectory = @"/var/mobile/Documents/FireGecko";
  if ([NSFileManager.defaultManager createDirectoryAtPath:publicDirectory withIntermediateDirectories:YES attributes:nil error:nil] &&
      access(publicDirectory.fileSystemRepresentation, W_OK) == 0) {
    gPublicDirectory = publicDirectory;
  }

  // The previous run's steps and exception.
  NSFileManager *files = NSFileManager.defaultManager;
  for (NSString *directory in @[ gDirectory, gPublicDirectory ?: @"" ]) {
    if (directory.length == 0) continue;
    NSString *current = [directory stringByAppendingPathComponent:@"breadcrumbs.txt"];
    NSString *previous = [directory stringByAppendingPathComponent:@"breadcrumbs-previous.txt"];
    [files removeItemAtPath:previous error:nil];
    [files moveItemAtPath:current toPath:previous error:nil];
    NSString *exception = [directory stringByAppendingPathComponent:@"exception.txt"];
    NSString *previousException = [directory stringByAppendingPathComponent:@"exception-previous.txt"];
    [files removeItemAtPath:previousException error:nil];
    [files moveItemAtPath:exception toPath:previousException error:nil];
  }
  gBreadcrumbFD = OpenAppend([gDirectory stringByAppendingPathComponent:@"breadcrumbs.txt"]);
  if (gPublicDirectory) {
    gPublicBreadcrumbFD = OpenAppend([gPublicDirectory stringByAppendingPathComponent:@"breadcrumbs.txt"]);
  }

  InstallSignalHandlers();
  gPreviousPreprocessor = objc_setExceptionPreprocessor(Preprocess);
  gPreviousUncaughtHandler = NSGetUncaughtExceptionHandler();
  NSSetUncaughtExceptionHandler(UncaughtHandler);
  FGBreadcrumb([NSString stringWithFormat:@"launch: %@", [Header() stringByReplacingOccurrencesOfString:@"\n" withString:@" · "]]);
  RecordImages();
  // Where the app's files go: Gecko's profile follows NSHomeDirectory(). Files
  // locked outside the app's own container get it killed when suspended
  // (0xdead10cc, "locked system files").
  NSString *container = @"?";
  Class proxyClass = NSClassFromString(@"LSApplicationProxy");
  if ([proxyClass respondsToSelector:NSSelectorFromString(@"applicationProxyForIdentifier:")]) {
    @try {
      id proxy = [proxyClass performSelector:NSSelectorFromString(@"applicationProxyForIdentifier:")
                               withObject:NSBundle.mainBundle.bundleIdentifier];
      NSURL *url = [proxy valueForKey:@"dataContainerURL"];
      container = url.path ?: @"none";
    } @catch (__unused id ignored) {
    }
  }
  FGBreadcrumb([NSString stringWithFormat:@"home: HOME=%s · NSHomeDirectory=%@ · data container=%@",
                                          getenv("HOME") ?: "-", NSHomeDirectory(), container]);
}

void FGBreadcrumb(NSString *step) {
  static NSDateFormatter *formatter;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    formatter = [NSDateFormatter new];
    formatter.dateFormat = @"HH:mm:ss.SSS";
  });
  NSString *line = [NSString stringWithFormat:@"%@ %@%@\n", [formatter stringFromDate:[NSDate date]],
                                              NSThread.isMainThread ? @"" : @"[bg] ", step];
  const char *bytes = line.UTF8String;
  size_t length = strlen(bytes);
  if (gBreadcrumbFD >= 0) write(gBreadcrumbFD, bytes, length);
  if (gPublicBreadcrumbFD >= 0) write(gPublicBreadcrumbFD, bytes, length);
}

void FGCrashCatcherMarkCleanExit(void) {
  FGBreadcrumb(kCleanExit);
}

NSString *FGCrashCatcherTakePendingReport(void) {
  NSString *breadcrumbs = ReadFile(@"breadcrumbs-previous.txt");
  NSString *exception = ReadFile(@"exception-previous.txt");
  BOOL uncaught = [exception containsString:@"UNCAUGHT"];
  BOOL signaled = [breadcrumbs containsString:@"=== signal "];
  NSArray<NSString *> *steps = [breadcrumbs componentsSeparatedByString:@"\n"];
  NSString *lastStep = nil;
  for (NSString *step in steps.reverseObjectEnumerator) {
    if (step.length) {
      lastStep = step;
      break;
    }
  }
  BOOL stoppedUncleanly = breadcrumbs.length > 0 && ![lastStep hasSuffix:kCleanExit];
  if (!uncaught && !stoppedUncleanly) return nil;

  NSMutableString *report = [NSMutableString string];
  [report appendString:@"=== FireGecko: report on the previous run ===\n"];
  [report appendString:uncaught   ? @"The app stopped on an Objective-C exception.\n"
                       : signaled ? @"The app stopped on a native crash (signal, see the steps).\n"
                                  : @"The previous run stopped before reaching the background (crash, or killed while open).\n"];
  if (exception.length) {
    [report appendFormat:@"\n--- last exception thrown%@ ---\n%@\n", uncaught ? @" (uncaught)" : @" (it may have been caught)", exception];
  }
  // Images and launch first, then the last steps (with a signal's stack).
  NSUInteger start = steps.count > 140 ? steps.count - 140 : 0;
  NSArray *lastSteps = [steps subarrayWithRange:NSMakeRange(start, steps.count - start)];
  [report appendFormat:@"\n--- last steps of the previous run ---\n%@\n", [lastSteps componentsJoinedByString:@"\n"]];
  WriteFile(@"FireGeckoCrash-last.txt", report);
  // Shown once: the previous run's files are replaced at the next launch.
  for (NSString *directory in @[ gDirectory ?: @"", gPublicDirectory ?: @"" ]) {
    if (directory.length == 0) continue;
    [NSFileManager.defaultManager removeItemAtPath:[directory stringByAppendingPathComponent:@"exception-previous.txt"] error:nil];
    [NSFileManager.defaultManager removeItemAtPath:[directory stringByAppendingPathComponent:@"breadcrumbs-previous.txt"] error:nil];
  }
  return report;
}

// Gecko's device_info_objc / DeviceInfoAvFoundation builds an array of
// AVCaptureDeviceType constants. Those from iOS 13 are weak imports: on iOS 12
// their slot in XUL's __got is NULL, and reading the constant through it is a
// crash (signal 11 at address 0x0, XUL + 0x4e9c9d0 in build 50). The slots are
// filled with the address of a type iOS 12 has; the list then only names the
// same camera type more than once.
int FGFillMissingCameraTypes(void) {
  const struct mach_header_64 *header = NULL;
  intptr_t slide = 0;
  for (uint32_t i = 0; i < _dyld_image_count(); i++) {
    const char *name = _dyld_get_image_name(i);
    const char *slash = name ? strrchr(name, '/') : NULL;
    if (slash && strcmp(slash, "/XUL") == 0) {
      header = (const struct mach_header_64 *)_dyld_get_image_header(i);
      slide = _dyld_get_image_vmaddr_slide(i);
      break;
    }
  }
  // The address of the constant itself (AVFoundation is loaded with XUL).
  void *wideAngle = dlsym(RTLD_DEFAULT, "AVCaptureDeviceTypeBuiltInWideAngleCamera");
  if (!header || !wideAngle) return -1;

  const struct segment_command_64 *linkedit = NULL;
  const struct symtab_command *symtab = NULL;
  const struct dysymtab_command *dysymtab = NULL;
  const uint8_t *cursor = (const uint8_t *)(header + 1);
  for (uint32_t i = 0; i < header->ncmds; i++) {
    const struct load_command *command = (const struct load_command *)cursor;
    if (command->cmd == LC_SYMTAB) symtab = (const void *)command;
    if (command->cmd == LC_DYSYMTAB) dysymtab = (const void *)command;
    if (command->cmd == LC_SEGMENT_64 && strcmp(((const struct segment_command_64 *)command)->segname, SEG_LINKEDIT) == 0) {
      linkedit = (const void *)command;
    }
    cursor += command->cmdsize;
  }
  if (!linkedit || !symtab || !dysymtab) return -1;
  uintptr_t base = (uintptr_t)(slide + linkedit->vmaddr - linkedit->fileoff);
  const struct nlist_64 *symbols = (const void *)(base + symtab->symoff);
  const char *strings = (const char *)(base + symtab->stroff);
  const uint32_t *indirect = (const uint32_t *)(base + dysymtab->indirectsymoff);

  int filled = 0;
  cursor = (const uint8_t *)(header + 1);
  for (uint32_t i = 0; i < header->ncmds; i++) {
    const struct load_command *command = (const struct load_command *)cursor;
    if (command->cmd == LC_SEGMENT_64) {
      const struct segment_command_64 *segment = (const void *)command;
      const struct section_64 *section = (const void *)(segment + 1);
      for (uint32_t j = 0; j < segment->nsects; j++, section++) {
        if ((section->flags & SECTION_TYPE) != S_NON_LAZY_SYMBOL_POINTERS) continue;
        void **slots = (void **)(slide + section->addr);
        for (uint64_t k = 0; k < section->size / sizeof(void *); k++) {
          uint32_t index = indirect[section->reserved1 + k];
          if (slots[k] || (index & (INDIRECT_SYMBOL_ABS | INDIRECT_SYMBOL_LOCAL)) || index >= symtab->nsyms) continue;
          const char *name = strings + symbols[index].n_un.n_strx;
          if (strncmp(name, "_AVCaptureDeviceTypeBuiltIn", 27) != 0) continue;
          slots[k] = wideAngle;
          filled++;
        }
      }
    }
    cursor += command->cmdsize;
  }
  return filled;
}
