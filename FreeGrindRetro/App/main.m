#import "FG.h"

// Crash guard: records uncaught Objective-C exceptions to crash.txt (shown
// at the next launch) and counts launches that did not survive 10 seconds,
// so a crash loop can recover (see FGAppDelegate).
static NSString *FGDataDir(void) {
	return [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject
		stringByAppendingPathComponent:@"FreeGrindRetro"];
}

static void FGExceptionHandler(NSException *exception) {
	NSString *text = [NSString stringWithFormat:@"%@: %@\n\n%@", exception.name, exception.reason,
		[exception.callStackSymbols componentsJoinedByString:@"\n"]];
	[[NSFileManager defaultManager] createDirectoryAtPath:FGDataDir() withIntermediateDirectories:YES attributes:nil error:nil];
	[text writeToFile:[FGDataDir() stringByAppendingPathComponent:@"crash.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

int main(int argc, char *argv[]) {
	@autoreleasepool {
		NSSetUncaughtExceptionHandler(&FGExceptionHandler);
		NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
		[d setInteger:[d integerForKey:@"fg.unfinishedLaunches"] + 1 forKey:@"fg.unfinishedLaunches"];
		[d synchronize];
		return UIApplicationMain(argc, argv, nil, NSStringFromClass([FGAppDelegate class]));
	}
}
