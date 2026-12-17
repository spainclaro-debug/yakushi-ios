#import "YKPerformance.h"
#import "YKServerManager.h"

#import <UIKit/UIKit.h>
#import <pthread.h>
#import <pthread/qos.h>
#import <string.h>
#import <sys/resource.h>
#import <unistd.h>

static NSString *const YKPerformanceDefaultsKey = @"YakushiPerformanceMode";
/// A modest bump: the app + server default to a 2 GB jetsam limit on this
/// device, so +200 MB leaves the 3 GB iPhone 7 Plus with room for the system
/// while giving browsing/loading more headroom than Performance Mode off.
static const int32_t YKPerformanceMemoryBoostMB = 200;

typedef struct {
    int32_t memlimit_active;
    uint32_t memlimit_active_attr;
    int32_t memlimit_inactive;
    uint32_t memlimit_inactive_attr;
} YKMemlimitProperties;

// Private libsystem call (sysctl syscall 440). Needs the
// com.apple.private.memorystatus entitlement on a jailbroken device, which the
// installer embeds in the app's ad-hoc signature.
extern int memorystatus_control(uint32_t command, int32_t pid, uint32_t flags,
                                void *buffer, size_t buffersize);

static const uint32_t YKMemCmdSetTaskLimit = 6;      // flags = limit in MB
static const uint32_t YKMemCmdGetLimitProperties = 8;

/// Limit each pid had before Performance Mode raised it, so turning it off
/// restores the system value exactly (jetsam limits live only for the process
/// lifetime, so an in-memory table is enough).
static NSMutableDictionary<NSNumber *, NSNumber *> *gPerformanceSavedLimits;

@implementation YKPerformance

+ (BOOL)enabled {
    return [[NSUserDefaults standardUserDefaults] boolForKey:YKPerformanceDefaultsKey];
}

+ (void)setEnabled:(BOOL)enabled {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:YKPerformanceDefaultsKey];
    [self apply];
}

+ (void)apply {
    BOOL on = self.enabled;

    // CPU: the highest QoS class this process is allowed to request for its
    // own threads (USER_INTERACTIVE on Apple platforms).
    pthread_set_qos_class_self_np(on ? QOS_CLASS_USER_INTERACTIVE : QOS_CLASS_USER_INITIATED, 0);

    // Keep the display awake while boosted so the web UI keeps rendering at
    // its full refresh rate instead of dimming/locking mid-browse.
    dispatch_async(dispatch_get_main_queue(), ^{
        UIApplication.sharedApplication.idleTimerDisabled = on;
    });

    pid_t server = [YKServerManager shared].serverPID;
    setpriority(PRIO_PROCESS, 0, on ? -5 : 0);
    if (server > 0) { setpriority(PRIO_PROCESS, server, on ? -5 : 0); }

    [self applyMemoryLimitForPid:getpid() enabled:on];
    if (server > 0) { [self applyMemoryLimitForPid:server enabled:on]; }
    NSLog(@"Yakushi: performance mode %@ (qos=%@, server pid %d, memory %+d MB)",
          on ? @"on" : @"off", on ? @"user-interactive" : @"user-initiated",
          (int)server, on ? YKPerformanceMemoryBoostMB : 0);
}

+ (void)applyMemoryLimitForPid:(pid_t)pid enabled:(BOOL)enabled {
    if (pid <= 0) { return; }
    if (!gPerformanceSavedLimits) { gPerformanceSavedLimits = [NSMutableDictionary dictionary]; }
    YKMemlimitProperties properties;
    memset(&properties, 0, sizeof(properties));
    if (memorystatus_control(YKMemCmdGetLimitProperties, pid, 0, &properties,
                             sizeof(properties)) != 0) {
        return; // entitlement missing or API unavailable: leave RAM untouched
    }
    int32_t current = properties.memlimit_active;
    if (current <= 0) { return; }
    NSNumber *key = @(pid);
    if (enabled) {
        NSNumber *saved = gPerformanceSavedLimits[key];
        if (!saved) {
            saved = @(current);
            gPerformanceSavedLimits[key] = saved;
        }
        int32_t target = saved.intValue + YKPerformanceMemoryBoostMB;
        if (target != current &&
            memorystatus_control(YKMemCmdSetTaskLimit, pid, (uint32_t)target, NULL, 0) != 0) {
            NSLog(@"Yakushi: memory boost for pid %d failed (errno %d)", (int)pid, errno);
        }
    } else {
        NSNumber *saved = gPerformanceSavedLimits[key];
        if (saved) {
            if (current != saved.intValue &&
                memorystatus_control(YKMemCmdSetTaskLimit, pid, (uint32_t)saved.intValue, NULL, 0) != 0) {
                NSLog(@"Yakushi: memory limit restore for pid %d failed (errno %d)", (int)pid, errno);
            }
            [gPerformanceSavedLimits removeObjectForKey:key];
        }
    }
}

@end
