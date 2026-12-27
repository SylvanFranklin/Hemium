// Run the real entry point and Blood observer with a tiny AppKit test double.
// All arguments use an explicit user directory so the user's data stays out.
#import <AppKit/AppKit.h>

#include <assert.h>
#include <string.h>

#include "hemium.h"

@interface TestButton : NSObject
@property(nonatomic, getter=isHidden) BOOL hidden;
@end
@implementation TestButton
@end

@interface BrowserNativeWidgetWindow : NSObject
@property(nonatomic, strong) NSArray<TestButton *> *buttons;
@property(nonatomic) BOOL missingZoomButton;
@end
@implementation BrowserNativeWidgetWindow
- (TestButton *)standardWindowButton:(NSUInteger)index {
    assert(index < 3);
    if (index == 2 && self.missingZoomButton) return nil;
    return self.buttons[index];
}
@end

static bool initialized = false;
void AperitifCheckInitialized(void) {
    initialized = true;
}

int ChromeMain(int argc, char **argv) {
    assert(initialized);
    assert(argc == 6);
    assert(!strcmp(argv[1], "--hide-window-buttons"));
    assert(!strcmp(argv[2], "--no-default-browser-check"));
    assert(!strcmp(argv[3], "--user-data-dir=temporary profile"));
    assert(!strcmp(argv[4], "--"));
    assert(!strcmp(argv[5], "https://example.invalid/?a=1"));
    assert(!argv[6]);

    @autoreleasepool {
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        BrowserNativeWidgetWindow *window = [BrowserNativeWidgetWindow new];
        window.buttons = @[[TestButton new], [TestButton new], [TestButton new]];
        for (NSNotificationName name in @[
                NSWindowDidBecomeKeyNotification, NSWindowDidResizeNotification,
                NSWindowDidEnterFullScreenNotification, NSWindowDidExitFullScreenNotification
        ]) {
            for (TestButton *button in window.buttons) button.hidden = NO;
            [center postNotificationName:name object:window];
            assert(!blood_last_trap_code());
            for (TestButton *button in window.buttons) assert(button.isHidden);
        }
        window.missingZoomButton = YES;
        [center postNotificationName:NSWindowDidResizeNotification object:window];
        assert(!blood_last_trap_code());
        assert(!hemium_update_window((uintptr_t)(__bridge void *)center));
    }
    puts("AppKit observer and Chromium argument checks passed");
    return 0;
}
