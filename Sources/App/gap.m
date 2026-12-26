// Lets the screen between the sensors and the camera show what is on it. While the system's own island is empty the display itself is dark in the whole cutout, over every window,
// and otherwise in a line around it. iOS does that with a kind of layer of which the display takes sixteen, those at the bottom first. The sixteen here lie behind the two holes and leave no room for the system's.
// They never change, so this draws once and then sleeps. gap <x> <y> <width> <height> [process]: for as long as that process lives, or else until told to stop.
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <fcntl.h>
#import <notify.h>

@interface CAContext : NSObject
+ (instancetype)remoteContextWithOptions:(NSDictionary *)options;
@property (readonly) uint32_t contextId;
@property (strong) CALayer *layer;
@end
@interface SBSAccessibilityWindowHostingController : NSObject
- (void)registerWindowWithContextID:(uint32_t)context atLevel:(double)level;
@end

int main(int argc, char **argv) {
    setsid();  // or it would end with the app
    CGRect cutout = CGRectMake(atof(argv[1]), atof(argv[2]), atof(argv[3]), atof(argv[4])), camera, sensors;
    CGRectDivide(cutout, &camera, &sensors, cutout.size.height, CGRectMaxXEdge);
    sensors.size.width -= 9;
    int token, file = argc > 5 ? 0 : open(argv[0], O_RDONLY | O_EXLOCK | O_NONBLOCK | O_CLOEXEC);
    if (file < 0) return 0;  // there is one already
    if (file) notify_register_dispatch("io.github.tenoms.inlay.gap", &token, dispatch_get_main_queue(), ^(__unused int t) { exit(0); });
    // Without its process, or without the app, there is nothing left to do.
    static dispatch_source_t end;
    end = file ? dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, file, DISPATCH_VNODE_DELETE, dispatch_get_main_queue())
        : dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, atoi(argv[5]), DISPATCH_PROC_EXIT, dispatch_get_main_queue());
    dispatch_source_set_event_handler(end, ^{ exit(0); });
    dispatch_resume(end);
    // SpringBoard forgets the layers when it starts anew.
    notify_register_dispatch("SBSpringBoardDidLaunchNotification", &token, dispatch_get_main_queue(), ^(__unused int t) { execv(argv[0], argv); });
    dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_LAZY);
    CALayer *all = [CALayer layer];
    all.frame = CGRectUnion(CGRectZero, cutout);
    [all setValue:@18 forKey:@"disableUpdateMask"];  // not in screenshots and recordings, which would show their edges
    for (int i = 0; i < 16; i++) {
        CALayer *layer = [NSClassFromString(@"CAGainMapLayer") layer];
        [layer setValue:@"gainBorder" forKey:@"renderMode"];
        layer.frame = i % 2 ? sensors : camera;
        layer.cornerRadius = cutout.size.height / 2;
        [all addSublayer:layer];
    }
    CAContext *context = [CAContext remoteContextWithOptions:@{@"displayable": @YES, @"ignoresHitTest": @YES, @"secure": @YES}];
    context.layer = all;
    [CATransaction flush];
    SBSAccessibilityWindowHostingController *host = [NSClassFromString(@"SBSAccessibilityWindowHostingController") new];
    [host registerWindowWithContextID:context.contextId atLevel:10000001];
    dispatch_main();
}
