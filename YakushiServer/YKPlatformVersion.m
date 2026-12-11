// Minimal stand-in for the compiler-rt helper clang emits for @available().
//
// Xcode links libclang_rt.ios.a which provides __isPlatformVersionAtLeast;
// the Linux clang toolchain used to build this app does not ship a Darwin
// runtime, so the check is answered with Foundation's runtime API instead.
// The app only ever runs on iOS/tvOS-class Darwin, so the platform argument
// does not need to distinguish between them.

#import <Foundation/Foundation.h>

int __isPlatformVersionAtLeast(unsigned platform, unsigned major, unsigned minor, unsigned subminor) {
    (void)platform;
    NSOperatingSystemVersion version = {
        .majorVersion = (NSInteger)major,
        .minorVersion = (NSInteger)minor,
        .patchVersion = (NSInteger)subminor,
    };
    return [NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:version] ? 1 : 0;
}
