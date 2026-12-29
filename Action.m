// LSUIElement action receiver. Switchblade's WASM sandbox can open a URL
// after a user gesture, but cannot spawn a process or hold an assertion.
#import <AppKit/AppKit.h>

@interface ActionReceiver : NSObject <NSApplicationDelegate>
@property(strong) NSPanel *panel;
@end

@implementation ActionReceiver
- (void)finish { [NSApp terminate:nil]; }

- (void)showResult:(NSString *)text {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = [NSFont systemFontOfSize:14 weight:NSFontWeightMedium];
    [label sizeToFit];
    NSRect screen = NSScreen.mainScreen.visibleFrame;
    CGFloat w = MIN(screen.size.width - 48, label.frame.size.width + 40);
    NSRect frame = NSMakeRect(round(NSMidX(screen) - w/2), NSMinY(screen) + 52, w, 44);
    self.panel = [[NSPanel alloc] initWithContentRect:frame
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    self.panel.opaque = NO;
    self.panel.backgroundColor = NSColor.clearColor;
    self.panel.ignoresMouseEvents = YES;
    self.panel.level = NSStatusWindowLevel;
    self.panel.hidesOnDeactivate = NO;
    NSVisualEffectView *glass = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, w, 44)];
    glass.material = NSVisualEffectMaterialHUDWindow;
    glass.state = NSVisualEffectStateActive;
    glass.wantsLayer = YES;
    glass.layer.cornerRadius = 22;
    glass.layer.masksToBounds = YES;
    self.panel.contentView = glass;
    label.frame = NSMakeRect(20, round((44-label.frame.size.height)/2), w-40, label.frame.size.height);
    [glass addSubview:label];
    [self.panel orderFrontRegardless];
    [self performSelector:@selector(finish) withObject:nil afterDelay:1.7];
}

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    if (!self.panel) [self performSelector:@selector(finish) withObject:nil afterDelay:2];
}

- (void)application:(NSApplication *)app openURLs:(NSArray<NSURL *> *)urls {
    NSURLComponents *u = [NSURLComponents componentsWithURL:urls.firstObject resolvingAgainstBaseURL:NO];
    NSString *scheme = NSBundle.mainBundle.infoDictionary[@"CFBundleURLTypes"][0][@"CFBundleURLSchemes"][0];
    NSString *op = u.host;
    if (![u.scheme isEqual:scheme] || !op || u.user || u.password || u.port || u.path.length || u.fragment ||
        ![@[@"start", @"stop", @"timer", @"extend", @"status"] containsObject:op]) return;
    NSMutableArray *args = [NSMutableArray arrayWithObject:op];
    if ([op isEqual:@"timer"] || [op isEqual:@"extend"]) {
        if (u.queryItems.count != 1 || ![u.queryItems.firstObject.name isEqual:@"duration"]) return;
        NSString *value = u.queryItems.firstObject.value;
        if (!value.length) {
            [NSObject cancelPreviousPerformRequestsWithTarget:self];
            NSAlert *alert = [NSAlert new];
            alert.messageText = [op isEqual:@"extend"] ? @"Extend Caffeine by" : @"Caffeinate for";
            NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0,0,270,25)];
            field.placeholderString = @"15m, 1h 20m, or half an hour";
            alert.accessoryView = field;
            [alert addButtonWithTitle:[op isEqual:@"extend"] ? @"Extend" : @"Start"];
            [alert addButtonWithTitle:@"Cancel"];
            alert.window.initialFirstResponder = field;
            [NSApp activateIgnoringOtherApps:YES];
            if ([alert runModal] != NSAlertFirstButtonReturn) { [self finish]; return; }
            value = field.stringValue;
        }
        [args addObject:value];
    } else if (u.query) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    NSURL *dir = NSBundle.mainBundle.bundleURL.URLByDeletingLastPathComponent;
    NSTask *task = [NSTask new];
    task.executableURL = [dir URLByAppendingPathComponent:@"caffeine"];
    task.arguments = args;
    NSPipe *out = [NSPipe pipe];
    task.standardOutput = out;
    if (![task launchAndReturnError:nil]) { [self showResult:@"Caffeine helper unavailable"]; return; }
    NSData *data = [out.fileHandleForReading readDataToEndOfFile];
    NSString *result = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    [self showResult:[result stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]];
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        ActionReceiver *receiver = [ActionReceiver new];
        app.delegate = receiver;
        [app run];
        return 0;
    }
}
