#include <hl.h>
#include <string.h>
#include <unistd.h>
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

/**
 * Files on iOS for HL/C programs (`qenesis.tools.editor.IosDocumentPicker`).
 *
 * Before the program starts, the working directory becomes the app's Documents folder
 * (`qenesis_ios_enter_documents`), which the Files app shows
 * (Info.plist sets UIFileSharingEnabled and LSSupportsOpeningDocumentsInPlace): the app bundle,
 * the default working directory, is read-only.
 *
 * The natives present the system document picker. UIKit answers later, on the main thread, so a
 * pick is polled: `files_open` or `files_export` starts one, `files_state` reports it and
 * `files_take_result` hands over the chosen path and returns to the idle state.
 * A picked file stays accessible (`startAccessingSecurityScopedResource`) until the app exits, so
 * the program can read it and write it again later.
 */

enum {
	PICK_IDLE = 0,
	PICK_PENDING = 1,
	PICK_CHOSEN = 2,
	PICK_CANCELLED = 3,
};

static int pick_state = PICK_IDLE;
static char *pick_result = NULL;

static void finish_pick(int state, NSString *text) {
	free(pick_result);
	pick_result = text != nil ? strdup([text fileSystemRepresentation]) : NULL;
	pick_state = state;
}

@interface QenesisDocumentPickerDelegate : NSObject <UIDocumentPickerDelegate>
@end

@implementation QenesisDocumentPickerDelegate
/** Records the first chosen document, or cancels if the picker returned none. */
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
	NSURL *url = urls.firstObject;
	if (url == nil) {
		finish_pick(PICK_CANCELLED, nil);
		return;
	}
	[url startAccessingSecurityScopedResource];
	finish_pick(PICK_CHOSEN, url.path);
}

/** Records cancellation of the document picker. */
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
	finish_pick(PICK_CANCELLED, nil);
}
@end

static QenesisDocumentPickerDelegate *pick_delegate = nil;

/** Makes the app's Documents folder the working directory; `SDL_main` in hlc_sdl_main.c calls it after SDL has entered the bundle. */
void qenesis_ios_enter_documents(void) {
	@autoreleasepool {
		NSURL *documents = [[NSFileManager defaultManager] URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].lastObject;
		if (documents != nil)
			chdir([documents fileSystemRepresentation]);
	}
}

static UIViewController *top_view_controller(void) {
	UIWindow *window = nil;
	for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
		if (![scene isKindOfClass:[UIWindowScene class]])
			continue;
		for (UIWindow *candidate in ((UIWindowScene *)scene).windows) {
			if (candidate.isKeyWindow) {
				window = candidate;
				break;
			}
			if (window == nil)
				window = candidate;
		}
	}
	UIViewController *controller = window.rootViewController;
	while (controller.presentedViewController != nil)
		controller = controller.presentedViewController;
	return controller;
}

static bool present_picker(UIDocumentPickerViewController *picker) {
	UIViewController *host = top_view_controller();
	if (host == nil)
		return false;
	if (pick_delegate == nil)
		pick_delegate = [[QenesisDocumentPickerDelegate alloc] init];
	picker.delegate = pick_delegate;
	picker.allowsMultipleSelection = NO;
	finish_pick(PICK_PENDING, nil);
	[host presentViewController:picker animated:YES completion:nil];
	return true;
}

/** Presents the picker for an existing file whose extension is one of the comma-separated `extensions`; false when a pick is under way or nothing can present it. */
HL_PRIM bool qenesis_ios_files_open(vbyte *extensions) {
	if (pick_state == PICK_PENDING)
		return false;
	NSMutableArray<UTType *> *types = [NSMutableArray array];
	for (NSString *extension in [[NSString stringWithUTF8String:(const char *)extensions] componentsSeparatedByString:@","]) {
		if (extension.length == 0)
			continue;
		UTType *type = [UTType typeWithFilenameExtension:extension conformingToType:UTTypeData];
		if (type != nil)
			[types addObject:type];
	}
	if (types.count == 0)
		[types addObject:UTTypeData];
	return present_picker([[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:NO]);
}

/** Presents the picker that moves the file at `path` to a folder the user chooses; false when a pick is under way or nothing can present it. */
HL_PRIM bool qenesis_ios_files_export(vbyte *path) {
	if (pick_state == PICK_PENDING)
		return false;
	NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:(const char *)path]];
	return present_picker([[UIDocumentPickerViewController alloc] initForExportingURLs:@[url] asCopy:NO]);
}

/** The state of the last pick: 0 idle, 1 pending, 2 chosen, 3 cancelled. */
HL_PRIM int qenesis_ios_files_state(void) {
	return pick_state;
}

/** The chosen path of a finished pick, or null; the picker returns to idle. */
HL_PRIM vbyte *qenesis_ios_files_take_result(void) {
	if (pick_state == PICK_PENDING)
		return NULL;
	vbyte *result = pick_result != NULL ? hl_copy_bytes((vbyte *)pick_result, (int)strlen(pick_result) + 1) : NULL;
	free(pick_result);
	pick_result = NULL;
	pick_state = PICK_IDLE;
	return result;
}

/**
 * Sharing (`qenesis.core.ShareSheet`): the program writes a file into the share folder, a folder
 * of the app's temporary folder, and presents the system share sheet for it. The sheet is
 * fire-and-forget: what the user does with it is not reported.
 */

/** The share folder (`<tmp>/qenesis-share`), created when missing; null when it cannot be. */
HL_PRIM vbyte *qenesis_ios_share_dir(void) {
	@autoreleasepool {
		NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"qenesis-share"];
		if (![[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil])
			return NULL;
		const char *path = [dir fileSystemRepresentation];
		return hl_copy_bytes((vbyte *)path, (int)strlen(path) + 1);
	}
}

/**
 * Presents the share sheet for the file at `path`; false when nothing can present it. On an iPad
 * the sheet is a popover, anchored to the middle of the screen without an arrow.
 */
static bool present_share(id item) {
	UIViewController *host = top_view_controller();
	if (host == nil || item == nil || [host isKindOfClass:[UIActivityViewController class]])
		return false;
	UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[item] applicationActivities:nil];
	UIPopoverPresentationController *popover = sheet.popoverPresentationController;
	if (popover != nil) {
		CGRect bounds = host.view.bounds;
		popover.sourceView = host.view;
		popover.sourceRect = CGRectMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds), 0, 0);
		popover.permittedArrowDirections = 0;
	}
	[host presentViewController:sheet animated:YES completion:nil];
	return true;
}

/** Presents the share sheet for a file path. */
HL_PRIM bool qenesis_ios_share_file(vbyte *path) {
	NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:(const char *)path]];
	return present_share(url);
}

/** Presents the share sheet for UTF-8 text. */
HL_PRIM bool qenomj_ios_share_text(vbyte *text) {
	@autoreleasepool {
		return present_share([NSString stringWithUTF8String:(const char *)text]);
	}
}
