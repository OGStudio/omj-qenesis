#include <hl.h>
#include <string.h>
#import <UIKit/UIKit.h>
#include <objc/runtime.h>

/** Universal links queued on the shared UIKit and SDL thread. */
static NSMutableArray<NSString *> *pending_layout_links;
static const NSUInteger max_pending_links = 8;
static const NSUInteger max_link_length = 112 * 1024;

static BOOL receive_layout_link(NSUserActivity *activity) {
	if (![activity.activityType isEqualToString:NSUserActivityTypeBrowsingWeb] || activity.webpageURL == nil)
		return NO;
	NSString *link = activity.webpageURL.absoluteString;
	if (link.length > max_link_length)
		return NO;
	NSURLComponents *parts = [NSURLComponents componentsWithURL:activity.webpageURL resolvingAgainstBaseURL:NO];
	NSString *fragment = parts.percentEncodedFragment;
	if (![parts.scheme isEqualToString:@"https"] || parts.port != nil || parts.user != nil || parts.password != nil
			|| parts.query != nil || (![fragment hasPrefix:@"l="] && ![fragment hasPrefix:@"c="]))
		return NO;
	NSBundle *bundle = [NSBundle mainBundle];
	NSString *host = [bundle objectForInfoDictionaryKey:@"QenomjLayoutShareHost"];
	NSString *path = parts.percentEncodedPath.length == 0 ? @"/" : parts.percentEncodedPath;
	if (host.length == 0 || ![host isEqualToString:parts.host.lowercaseString]
			|| ![path isEqualToString:[bundle objectForInfoDictionaryKey:@"QenomjLayoutSharePath"]])
		return NO;
	if (pending_layout_links == nil)
		pending_layout_links = [[NSMutableArray alloc] init];
	if (pending_layout_links.count == max_pending_links)
		[pending_layout_links removeObjectAtIndex:0];
	[pending_layout_links addObject:link];
	return YES;
}

/** Returns the next queued Universal Link as NUL-terminated UTF-8, or null. */
HL_PRIM vbyte *qenomj_ios_take_layout_link(void) {
	@autoreleasepool {
		NSString *link = pending_layout_links.firstObject;
		if (link == nil)
			return NULL;
		[pending_layout_links removeObjectAtIndex:0];
		const char *text = link.UTF8String;
		return hl_copy_bytes((vbyte *)text, (int)strlen(text) + 1);
	}
}

/** SDL's scene delegate, exposed by the static library. */
@interface SDLUIKitSceneDelegate : NSObject <UIApplicationDelegate, UIWindowSceneDelegate>
/** Returns the scene delegate class selected by SDL. */
+ (NSString *)getSceneDelegateClassName;
@end

/** Extends SDL's scene lifecycle with Universal Link capture. */
@interface QenomjSceneDelegate : SDLUIKitSceneDelegate
@end

static NSString *qenomj_scene_delegate_class(id delegate, SEL selector) {
	return NSStringFromClass([QenomjSceneDelegate class]);
}

@implementation QenomjSceneDelegate

/** Registers the Qenomj scene delegate with SDL at load time. */
+ (void)load {
	Method method = class_getClassMethod([SDLUIKitSceneDelegate class], @selector(getSceneDelegateClassName));
	method_setImplementation(method, (IMP)qenomj_scene_delegate_class);
}

/** Selects the Qenomj delegate for the connecting scene. */
- (UISceneConfiguration *)application:(UIApplication *)application
		configurationForConnectingSceneSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
	UISceneConfiguration *config = [super application:application configurationForConnectingSceneSession:session options:options];
	config.delegateClass = [QenomjSceneDelegate class];
	return config;
}

/** Queues Universal Links delivered at scene launch. */
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
	for (NSUserActivity *activity in options.userActivities)
		receive_layout_link(activity);
	[super scene:scene willConnectToSession:session options:options];
}

/** Queues a Universal Link delivered to an existing scene. */
- (void)scene:(UIScene *)scene continueUserActivity:(NSUserActivity *)activity {
	receive_layout_link(activity);
}

/** Handles a Universal Link delivered to the application delegate. */
- (BOOL)application:(UIApplication *)application continueUserActivity:(NSUserActivity *)activity
		restorationHandler:(void (^)(NSArray<id<UIUserActivityRestoring>> *))restore {
	return receive_layout_link(activity);
}

@end
