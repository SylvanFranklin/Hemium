// Chromium's outer macOS application entry point. Child processes still use
// the original helper entry point built and signed with the framework.
#import <Foundation/Foundation.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "hemium.h"

extern void AperitifCheckInitialized(void);
extern int ChromeMain(int, char **);

__attribute__((constructor)) static void check_aperitif(void) {
    AperitifCheckInitialized();
}

// AppKit needs an Objective-C target for the selectors registered by Blood.
@interface HemiumWindowObserver : NSObject
@end

@implementation HemiumWindowObserver
+ (void)windowChanged:(NSNotification *)note {
    hemium_update_window((uintptr_t)(__bridge void *)note.object);
}
@end

static bool uses_default_profile(int argc, char **argv) {
    const char option[] = "--user-data-dir";
    for (int i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--")) break;
        if (!strcmp(argv[i], option) ||
            !strncmp(argv[i], "--user-data-dir=", sizeof option)) {
            return false;
        }
    }
    return true;
}

int main(int argc, char **argv) {
    const int status = uses_default_profile(argc, argv) ? hemium_prepare() : 0;
    @autoreleasepool {
        if (status < 0 || blood_last_trap_code() || !hemium_observe_windows()) {
            fputs("Hemium could not start. Check your profile and the Blood runtime.\n", stderr);
            return EXIT_FAILURE;
        }
    }

    // Put the switch before any end-of-options delimiter or URLs supplied by
    // Launch Services. Helium uses it to reclaim the caption button bounds.
    const int added = status == 1 ? 3 : 2;
    char **args = calloc((size_t)argc + added + 1, sizeof(*args));
    if (!args) return EXIT_FAILURE;
    args[0] = argv[0];
    args[1] = "--hide-window-buttons";
    // Keep the current default browser and avoid a second-launch infobar.
    args[2] = "--no-default-browser-check";
    if (status == 1) args[3] = "--hemium-import";
    memcpy(args + 1 + added, argv + 1, (size_t)(argc - 1) * sizeof(*args));
    exit(ChromeMain(argc + added, args));
}
