#import "YKAppDelegate.h"
#import "YKRootViewController.h"
#import "YKServerManager.h"
#import "YKTheme.h"
#import "YKPerformance.h"
#import "YKJVM.h"
#import "YKKeiyoushiBridge.h"

#import <AVFoundation/AVFoundation.h>
#import <sys/resource.h>

@interface YKAppDelegate ()
@property (nonatomic, strong) YKRootViewController *rootController;
@property (nonatomic, strong) AVAudioPlayer *keepAlivePlayer;
@property (nonatomic, assign) UIBackgroundTaskIdentifier backgroundTask;
@end

@implementation YKAppDelegate

/// The Tanoshi server keeps one worker process per installed extension, and
/// each worker holds two pipes open in the server. The default soft limit
/// (256 fds) is exhausted around ~120 extensions, so raise it before any
/// server process is spawned (children inherit the limit).
static void YKRaiseFileDescriptorLimit(void) {
    struct rlimit limit;
    if (getrlimit(RLIMIT_NOFILE, &limit) != 0) { return; }
    rlim_t want = 8192;
    if (limit.rlim_max != RLIM_INFINITY && limit.rlim_max < want) {
        want = limit.rlim_max;
    }
    if (limit.rlim_cur < want) {
        limit.rlim_cur = want;
        setrlimit(RLIMIT_NOFILE, &limit);
    }
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    YKRaiseFileDescriptorLimit();
    // Restore the saved Performance Mode boost (the web UI reports changes too).
    [YKPerformance apply];
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.rootController = [[YKRootViewController alloc] init];
    self.window.rootViewController = self.rootController;
    self.window.backgroundColor = YKColorBackground();
    [self.window makeKeyAndVisible];

    [self configureAudioSession];

    [[UIApplication sharedApplication] setIdleTimerDisabled:YES]; // a server should not nap

    YKServerManager *manager = [YKServerManager shared];
    if (!manager.isRunning) {
        [manager start];
    }

    // Bring up the embedded JVM + Tachiyomi extension host in the background;
    // the Keiyoushi bridge uses it once it is ready.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSError *jvmError = nil;
        if ([[YKJVM shared] startWithError:&jvmError]) {
            NSString *response = [[YKJVM shared] dispatchJSON:@"{\"operation\":\"ping\"}"
                                                         error:&jvmError];
            NSLog(@"Yakushi: JVM ready (ping: %@)", response ?: jvmError.localizedDescription);
            [[YKKeiyoushiBridge shared] start];
        } else {
            NSLog(@"Yakushi: JVM unavailable: %@", jvmError.localizedDescription);
        }
    });
    self.backgroundTask = UIBackgroundTaskInvalid;
    return YES;
}

#pragma mark - Background keep-alive

- (void)configureAudioSession {
    NSError *error = nil;
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback
             withOptions:AVAudioSessionCategoryOptionMixWithOthers
                   error:&error];
    if (error) {
        NSLog(@"Yakushi: audio session setup failed: %@", error);
    }
}

/// A one second silent PCM buffer looped forever. iOS keeps an app that owns
/// an active audio session running, which in turn keeps the server process and
/// its extension workers alive while the phone is locked or another app is in
/// the foreground.
- (NSData *)silentWAVData {
    const int sampleRate = 8000;
    const int seconds = 1;
    const int channels = 1;
    const int bitsPerSample = 16;
    const int dataSize = sampleRate * seconds * channels * bitsPerSample / 8;
    NSMutableData *data = [NSMutableData dataWithCapacity:44 + dataSize];

    uint32_t chunkSize = 36 + dataSize;
    uint32_t byteRate = sampleRate * channels * bitsPerSample / 8;
    uint16_t blockAlign = channels * bitsPerSample / 8;
    uint16_t bits = bitsPerSample;
    uint16_t format = 1;
    uint16_t channelCount = channels;
    uint32_t rate = sampleRate;
    uint32_t subchunk2 = dataSize;
    uint32_t fmtSize = 16;
    uint16_t audioFormat = format;

    [data appendBytes:"RIFF" length:4];
    [data appendBytes:&chunkSize length:4];
    [data appendBytes:"WAVEfmt " length:8];
    [data appendBytes:&fmtSize length:4];
    [data appendBytes:&audioFormat length:2];
    [data appendBytes:&channelCount length:2];
    [data appendBytes:&rate length:4];
    [data appendBytes:&byteRate length:4];
    [data appendBytes:&blockAlign length:2];
    [data appendBytes:&bits length:2];
    [data appendBytes:"data" length:4];
    [data appendBytes:&subchunk2 length:4];
    [data setLength:data.length + dataSize]; // zero filled: silence
    return data;
}

- (void)startKeepAliveAudio {
    if (self.keepAlivePlayer.isPlaying) { return; }
    NSError *error = nil;
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setActive:YES error:&error];
    if (error) {
        NSLog(@"Yakushi: could not activate audio session: %@", error);
        return;
    }
    self.keepAlivePlayer = [[AVAudioPlayer alloc] initWithData:[self silentWAVData] error:&error];
    if (!self.keepAlivePlayer) {
        NSLog(@"Yakushi: silent player failed: %@", error);
        return;
    }
    self.keepAlivePlayer.numberOfLoops = -1;
    self.keepAlivePlayer.volume = 0.0;
    [self.keepAlivePlayer prepareToPlay];
    [self.keepAlivePlayer play];
    NSLog(@"Yakushi: background keep-alive started");
}

- (void)stopKeepAliveAudio {
    if (self.keepAlivePlayer) {
        [self.keepAlivePlayer stop];
        self.keepAlivePlayer = nil;
        [[AVAudioSession sharedInstance] setActive:NO
                                       withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation
                                             error:nil];
        NSLog(@"Yakushi: background keep-alive stopped");
    }
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
    YKServerManager *manager = [YKServerManager shared];
    if (manager.keepAliveInBackground && (manager.isRunning || manager.isStarting)) {
        [self startKeepAliveAudio];
    }
    __weak typeof(self) weakSelf = self;
    self.backgroundTask = [[UIApplication sharedApplication] beginBackgroundTaskWithName:@"YakushiServer"
                                                                     expirationHandler:^{
        [weakSelf endBackgroundTaskIfNeeded];
    }];
}

- (void)applicationWillEnterForeground:(UIApplication *)application {
    [self stopKeepAliveAudio];
    [self endBackgroundTaskIfNeeded];
    YKServerManager *manager = [YKServerManager shared];
    if (!manager.isRunning && !manager.isStarting) {
        [manager start];
    }
}

- (void)endBackgroundTaskIfNeeded {
    if (self.backgroundTask != UIBackgroundTaskInvalid) {
        [[UIApplication sharedApplication] endBackgroundTask:self.backgroundTask];
        self.backgroundTask = UIBackgroundTaskInvalid;
    }
}

- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url
            options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    NSLog(@"Yakushi: openURL %@", url.absoluteString);
    if (![url.scheme isEqualToString:@"yakisiserver"]) { return NO; }
    NSString *action = url.host;
    if (action.length == 0) {
        action = [url.path stringByTrimmingCharactersInSet:
                  [NSCharacterSet characterSetWithCharactersInString:@"/"]];
    }
    if ([action isEqualToString:@"server"]) {
        [self.rootController presentServerSheet];
    } else if ([action isEqualToString:@"reload"]) {
        [self.rootController reloadWebContent];
    } else if ([action isEqualToString:@"update-all"]) {
        [self.rootController updateAllSources];
    } else if ([action isEqualToString:@"performance"]) {
        NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
        NSString *on = @"0";
        for (NSURLQueryItem *item in components.queryItems) {
            if ([item.name isEqualToString:@"on"]) { on = item.value ?: @"1"; }
        }
        BOOL enabled = ![on isEqualToString:@"0"] && ![on.lowercaseString isEqualToString:@"false"];
        [self.rootController setPerformanceMode:enabled];
    } else if ([action isEqualToString:@"sources"]) {
        NSString *input = nil;
        NSString *tabValue = nil;
        NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
        for (NSURLQueryItem *item in components.queryItems) {
            if ([item.name isEqualToString:@"add"]) { input = item.value; }
            if ([item.name isEqualToString:@"tab"]) { tabValue = item.value.lowercaseString; }
        }
        NSInteger tabIndex = 0;
        if (input.length) {
            // Adding/selecting a repository shows its Add Source list unless the
            // caller explicitly asks for the Installed tab.
            tabIndex = ([tabValue isEqualToString:@"installed"] || [tabValue isEqualToString:@"0"]) ? 0 : 1;
            [self.rootController presentSourcesWithRepositoryInput:input tab:tabIndex];
        } else {
            tabIndex = ([tabValue isEqualToString:@"add"] || [tabValue isEqualToString:@"1"]) ? 1 : 0;
            [self.rootController presentSourcesTab:tabIndex];
        }
    } else if ([action isEqualToString:@"keiyoushi-install"]) {
        NSString *name = nil;
        NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
        for (NSURLQueryItem *item in components.queryItems) {
            if ([item.name isEqualToString:@"name"]) { name = item.value; }
        }
        [self.rootController installKeiyoushiNamed:name];
    } else if ([action isEqualToString:@"backup"]) {
        [self.rootController saveBackupNow];
    } else if ([action isEqualToString:@"restore"]) {
        [self.rootController openRestorePicker];
    } else if ([action isEqualToString:@"restore-latest"]) {
        [self.rootController restoreLatestBackupNow];
    } else if ([action isEqualToString:@"install"]) {
        NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
        NSString *name = nil;
        NSString *repo = nil;
        for (NSURLQueryItem *item in components.queryItems) {
            if ([item.name isEqualToString:@"name"]) { name = item.value; }
            if ([item.name isEqualToString:@"repo"]) { repo = item.value; }
        }
        NSLog(@"Yakushi: install name=%@ repo=%@", name, repo);
        if (name.length) { [self.rootController installSourceNamed:name repositoryInput:repo]; }
    }
    return YES;
}

- (void)applicationWillTerminate:(UIApplication *)application {
    [[YKServerManager shared] stop];
}

@end
