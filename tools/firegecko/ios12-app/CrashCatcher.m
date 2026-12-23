// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

#import "CrashCatcher.h"

#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <fcntl.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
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

  gPreviousPreprocessor = objc_setExceptionPreprocessor(Preprocess);
  gPreviousUncaughtHandler = NSGetUncaughtExceptionHandler();
  NSSetUncaughtExceptionHandler(UncaughtHandler);
  FGBreadcrumb([NSString stringWithFormat:@"launch: %@", [Header() stringByReplacingOccurrencesOfString:@"\n" withString:@" · "]]);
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
  [report appendString:uncaught ? @"The app stopped on an Objective-C exception.\n"
                                : @"The previous run stopped before reaching the background (crash, or killed while open).\n"];
  if (exception.length) {
    [report appendFormat:@"\n--- last exception thrown%@ ---\n%@\n", uncaught ? @" (uncaught)" : @" (it may have been caught)", exception];
  }
  NSUInteger start = steps.count > 60 ? steps.count - 60 : 0;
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
