// Screen audit for the StareTests bundle, injected into xctest by
// Scripts/tests/screen-audit.sh (DYLD_INSERT_LIBRARIES). It never changes what
// a test does; it only records, per test case:
//
//   <test>\tshown\t<window class>\t<FULLSCREEN|window>\t<WxH>
//       a window ordered onto the screen, caught synchronously in the
//       NSWindow ordering calls, so the line names the test that did it;
//   <test>\tleaked\t<window class>\t<FULLSCREEN|window>\t<WxH>
//       a window still visible when the test finished, before the
//       TestWindowBackstop sweep runs.
//
// Output goes to the path in STARE_AUDIT_OUT; without it the library does
// nothing.
#import <AppKit/AppKit.h>
#import <XCTest/XCTest.h>
#import <objc/runtime.h>

static NSString *current = @"(no test)";
static FILE *out;

static NSString *describe(NSWindow *window) {
  NSRect frame = window.frame;
  NSRect screen = (window.screen ?: NSScreen.mainScreen).frame;
  BOOL full = frame.size.width * frame.size.height >= screen.size.width * screen.size.height * 0.5;
  return [NSString stringWithFormat:@"%@\t%@\t%.0fx%.0f", NSStringFromClass(window.class),
                                    full ? @"FULLSCREEN" : @"window", frame.size.width, frame.size.height];
}

static void record(NSString *event, NSWindow *window) {
  fprintf(out, "%s\t%s\t%s\n", current.UTF8String, event.UTF8String, describe(window).UTF8String);
  fflush(out);
}

@interface StareScreenAudit : NSObject <XCTestObservation>
@end

@implementation StareScreenAudit
- (void)testCaseWillStart:(XCTestCase *)testCase {
  current = testCase.name;
}
- (void)testCaseDidFinish:(XCTestCase *)testCase {
  for (NSWindow *window in NSApp.windows) {
    if (window.isVisible) record(@"leaked", window);
  }
  current = @"(between tests)";
}
@end

// Every way a window reaches the screen ends in one of these four calls.
static void (*originalOrderWindow)(id, SEL, NSWindowOrderingMode, NSInteger);
static void (*originalOrderFrontRegardless)(id, SEL);
static void (*originalOrderFront)(id, SEL, id);
static void (*originalMakeKeyAndOrderFront)(id, SEL, id);

static void auditedOrderWindow(NSWindow *self, SEL cmd, NSWindowOrderingMode place, NSInteger other) {
  originalOrderWindow(self, cmd, place, other);
  if (place != NSWindowOut && self.isVisible) record(@"shown", self);
}
static void auditedOrderFrontRegardless(NSWindow *self, SEL cmd) {
  originalOrderFrontRegardless(self, cmd);
  if (self.isVisible) record(@"shown", self);
}
static void auditedOrderFront(NSWindow *self, SEL cmd, id sender) {
  originalOrderFront(self, cmd, sender);
  if (self.isVisible) record(@"shown", self);
}
static void auditedMakeKeyAndOrderFront(NSWindow *self, SEL cmd, id sender) {
  originalMakeKeyAndOrderFront(self, cmd, sender);
  if (self.isVisible) record(@"shown", self);
}

static IMP replace(SEL selector, IMP implementation) {
  return method_setImplementation(class_getInstanceMethod([NSWindow class], selector), implementation);
}

__attribute__((constructor)) static void install(void) {
  const char *path = getenv("STARE_AUDIT_OUT");
  if (!path) return;
  out = fopen(path, "w");
  if (!out) return;
  originalOrderWindow = (void *)replace(@selector(orderWindow:relativeTo:), (IMP)auditedOrderWindow);
  originalOrderFrontRegardless = (void *)replace(@selector(orderFrontRegardless), (IMP)auditedOrderFrontRegardless);
  originalOrderFront = (void *)replace(@selector(orderFront:), (IMP)auditedOrderFront);
  originalMakeKeyAndOrderFront = (void *)replace(@selector(makeKeyAndOrderFront:), (IMP)auditedMakeKeyAndOrderFront);
  dispatch_async(dispatch_get_main_queue(), ^{
    [[XCTestObservationCenter sharedTestObservationCenter] addTestObserver:[StareScreenAudit new]];
  });
}
