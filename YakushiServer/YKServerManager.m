#import "YKServerManager.h"
#import "YKPerformance.h"

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <netinet/in.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

NSString *const YKServerStateDidChangeNotification = @"YKServerStateDidChangeNotification";

static NSString *const YKPortDefaultsKey = @"YakushiServerPort";
static NSString *const YKKeepAliveDefaultsKey = @"YakushiKeepAliveInBackground";
static const NSInteger YKDefaultPort = 8080;

@interface YKServerManager ()
@property (nonatomic, readwrite) YKServerState state;
@property (nonatomic, readwrite) NSInteger port;
@property (nonatomic, readwrite) NSString *dataDirectory;
@property (nonatomic, readwrite) NSString *configPath;
@property (nonatomic, readwrite) NSString *logPath;
@property (nonatomic, readwrite) NSString *binaryPath;
@property (nonatomic, readwrite) NSString *pluginsDirectory;
@end

@implementation YKServerManager {
    pid_t _pid;
    BOOL _stopping;
    NSInteger _restartAttempts;
    BOOL _hasEverStarted;
    dispatch_queue_t _probeQueue;
}

+ (instancetype)shared {
    static YKServerManager *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[YKServerManager alloc] init]; });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _probeQueue = dispatch_queue_create("dev.spainclaro.yakushi.probe", DISPATCH_QUEUE_SERIAL);
        _state = YKServerStateStopped;
        _pid = 0;
        [self resolvePaths];
        NSInteger stored = [[NSUserDefaults standardUserDefaults] integerForKey:YKPortDefaultsKey];
        _port = (stored >= 1024 && stored <= 65535) ? stored : YKDefaultPort;
    }
    return self;
}

#pragma mark - Paths

- (void)resolvePaths {
    NSString *root = [self writableRootDirectory];
    _dataDirectory = [root copy];
    _configPath = [_dataDirectory stringByAppendingPathComponent:@"config.yml"];
    _logPath = [_dataDirectory stringByAppendingPathComponent:@"server.log"];
    _pluginsDirectory = [_dataDirectory stringByAppendingPathComponent:@"plugins"];
    NSString *bundleBinary = [[NSBundle mainBundle] pathForResource:@"tanoshi" ofType:nil];
    _binaryPath = bundleBinary ?: [[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:@"tanoshi"];
}

/// The app is normally installed as a jailbreak system app, in which case
/// NSHomeDirectory() is /var/mobile and there is no per-app container. Prefer
/// the user-visible Documents folder in both cases.
- (NSString *)writableRootDirectory {
    NSString *home = NSHomeDirectory();
    NSMutableArray<NSString *> *candidates = [NSMutableArray array];
    if (home.length) {
        [candidates addObject:[home stringByAppendingPathComponent:@"Documents/Yakushi"]];
        [candidates addObject:[home stringByAppendingPathComponent:@"Library/Yakushi"]];
    }
    [candidates addObject:@"/var/mobile/Documents/Yakushi"];
    [candidates addObject:[NSTemporaryDirectory() stringByAppendingPathComponent:@"Yakushi"]];

    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *candidate in candidates) {
        NSString *probe = [candidate stringByAppendingPathComponent:@".writable-probe"];
        if ([fm createDirectoryAtPath:candidate withIntermediateDirectories:YES attributes:nil error:nil]
            && [@"1" writeToFile:probe atomically:YES encoding:NSUTF8StringEncoding error:nil]) {
            [fm removeItemAtPath:probe error:nil];
            return candidate;
        }
    }
    return NSTemporaryDirectory();
}

- (void)ensureDirectories {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray<NSString *> *dirs = @[
        self.dataDirectory,
        self.pluginsDirectory,
        [self.dataDirectory stringByAppendingPathComponent:@"manga"],
        [self.dataDirectory stringByAppendingPathComponent:@"downloads"],
        [self.dataDirectory stringByAppendingPathComponent:@"cache"],
    ];
    for (NSString *dir in dirs) {
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    }
}

#pragma mark - Config

- (NSString *)yamlQuoted:(NSString *)value {
    return [NSString stringWithFormat:@"\"%@\"", [value stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""]];
}

- (NSString *)generateSecret {
    static NSString *const alphabet = @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
    NSMutableString *secret = [NSMutableString stringWithCapacity:16];
    uint8_t bytes[16];
    arc4random_buf(bytes, sizeof(bytes));
    for (int i = 0; i < 16; i++) {
        [secret appendFormat:@"%C", [alphabet characterAtIndex:bytes[i] % alphabet.length]];
    }
    return secret;
}

- (void)writeDefaultConfigIfNeeded {
    if ([[NSFileManager defaultManager] fileExistsAtPath:self.configPath]) {
        return;
    }
    NSString *home = self.dataDirectory;
    NSString *config = [NSString stringWithFormat:
        @"# Yakushi configuration - managed by the Yakushi iOS app.\n"
         "# Paths must stay absolute; `secret` must stay exactly 16 characters.\n"
         "base_url: null\n"
         "port: %ld\n"
         "database_path: %@\n"
         "create_database: true\n"
         "secret: %@\n"
         "update_interval: 3600\n"
         "max_concurrent_update_sources: 2\n"
         "auto_download_chapters: false\n"
         "plugin_path: %@\n"
         "extension:\n"
         "  max_concurrent_calls_per_source: 8\n"
         "  metadata_timeout_secs: 30\n"
         "  image_timeout_secs: 120\n"
         "local_path: %@\n"
         "download_path: %@\n"
         "cache_path: %@\n"
         "enable_playground: false\n"
         "telegram: null\n"
         "pushover: null\n"
         "gotify: null\n"
         "myanimelist: null\n"
         "anilist: null\n",
        (long)self.port,
        [self yamlQuoted:[home stringByAppendingPathComponent:@"tanoshi.db"]],
        [self yamlQuoted:[self generateSecret]],
        [self yamlQuoted:self.pluginsDirectory],
        [self yamlQuoted:[home stringByAppendingPathComponent:@"manga"]],
        [self yamlQuoted:[home stringByAppendingPathComponent:@"downloads"]],
        [self yamlQuoted:[home stringByAppendingPathComponent:@"cache"]]
    ];
    [config writeToFile:self.configPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

- (void)stageBundledPlugins {
    NSString *bundled = [[NSBundle mainBundle] pathForResource:@"plugins" ofType:nil];
    NSFileManager *fm = NSFileManager.defaultManager;
    if (!bundled) { return; }
    NSArray<NSString *> *entries = [fm contentsOfDirectoryAtPath:bundled error:nil];
    for (NSString *name in entries) {
        if (![name.pathExtension isEqualToString:@"dylib"]) { continue; }
        NSString *destination = [self.pluginsDirectory stringByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:destination]) { continue; }
        [fm copyItemAtPath:[bundled stringByAppendingPathComponent:name] toPath:destination error:nil];
        chmod(destination.fileSystemRepresentation, 0755);
    }
}

#pragma mark - Ports

- (BOOL)canBindPort:(NSInteger)port {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) { return NO; }
    int yes = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = htons((uint16_t)port);
    BOOL ok = bind(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0;
    close(fd);
    return ok;
}

- (NSInteger)choosePort {
    if ([self canBindPort:self.port]) { return self.port; }
    for (NSInteger candidate = YKDefaultPort; candidate < YKDefaultPort + 40; candidate++) {
        if ([self canBindPort:candidate]) { return candidate; }
    }
    return self.port;
}

#pragma mark - Process

- (void)setState:(YKServerState)state {
    if (_state == state) { return; }
    _state = state;
    void (^handler)(void) = self.stateChangedHandler;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:YKServerStateDidChangeNotification object:self];
        if (handler) { handler(); }
    });
}

- (void)start {
    if (_pid > 0 || self.state == YKServerStateStarting) { return; }

    [self ensureDirectories];
    [self writeDefaultConfigIfNeeded];
    [self stageBundledPlugins];

    NSString *binary = self.binaryPath;
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:binary]) {
        NSLog(@"Yakushi: server binary missing at %@", binary);
        self.state = YKServerStateFailed;
        return;
    }

    NSInteger port = [self choosePort];
    if (port != self.port) {
        self.port = port;
        [[NSUserDefaults standardUserDefaults] setInteger:port forKey:YKPortDefaultsKey];
        // The config pins the port; rewrite it so the server and the UI agree.
        [[NSFileManager defaultManager] removeItemAtPath:self.configPath error:nil];
        [self writeDefaultConfigIfNeeded];
    }

    NSString *logPath = self.logPath;
    int logFD = open(logPath.fileSystemRepresentation, O_CREAT | O_WRONLY | O_APPEND, 0644);

    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    if (logFD >= 0) {
        posix_spawn_file_actions_adddup2(&actions, logFD, STDOUT_FILENO);
        posix_spawn_file_actions_adddup2(&actions, logFD, STDERR_FILENO);
        posix_spawn_file_actions_addclose(&actions, logFD);
    }
    posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0);

    posix_spawnattr_t attributes;
    posix_spawnattr_init(&attributes);
    posix_spawnattr_setflags(&attributes, POSIX_SPAWN_CLOEXEC_DEFAULT);

    NSMutableArray<NSString *> *arguments = [NSMutableArray arrayWithObjects:binary, @"--config", self.configPath, nil];

    // Environment: inherit, then pin the Tanoshi home and log level.
    NSMutableArray<NSString *> *environment = [NSMutableArray array];
    for (char **entry = environ; entry && *entry; entry++) {
        NSString *item = [NSString stringWithUTF8String:*entry];
        if (!item) { continue; }
        if ([item hasPrefix:@"TANOSHI_HOME="] || [item hasPrefix:@"RUST_LOG="] ||
            [item hasPrefix:@"RUST_BACKTRACE="] || [item hasPrefix:@"TANOSHI_LOG="]) {
            continue;
        }
        [environment addObject:item];
    }
    [environment addObject:[@"TANOSHI_HOME=" stringByAppendingString:self.dataDirectory]];
    [environment addObject:@"RUST_LOG=info,tanoshi=info,tanoshi_vm=info"];
    [environment addObject:@"RUST_BACKTRACE=1"];

    char **argv = calloc(arguments.count + 1, sizeof(char *));
    for (NSUInteger i = 0; i < arguments.count; i++) {
        argv[i] = strdup(arguments[i].UTF8String);
    }
    char **envp = calloc(environment.count + 1, sizeof(char *));
    for (NSUInteger i = 0; i < environment.count; i++) {
        envp[i] = strdup(environment[i].UTF8String);
    }

    pid_t pid = 0;
    int rc = posix_spawn(&pid, binary.fileSystemRepresentation, &actions, &attributes, argv, envp);

    for (NSUInteger i = 0; i < arguments.count; i++) { free(argv[i]); }
    free(argv);
    for (NSUInteger i = 0; i < environment.count; i++) { free(envp[i]); }
    free(envp);
    posix_spawn_file_actions_destroy(&actions);
    posix_spawnattr_destroy(&attributes);
    if (logFD >= 0) { close(logFD); }

    if (rc != 0) {
        NSLog(@"Yakushi: posix_spawn failed rc=%d errno=%d", rc, errno);
        self.state = YKServerStateFailed;
        return;
    }

    _pid = pid;
    [YKPerformance apply];
    _stopping = NO;
    _hasEverStarted = YES;
    NSLog(@"Yakushi: started server pid=%d port=%ld home=%@", (int)pid, (long)self.port, self.dataDirectory);
    self.state = YKServerStateStarting;

    // Reap the child on a dedicated thread; this also detects crashes.
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        int status = 0;
        pid_t waited = waitpid(pid, &status, 0);
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf childExited:waited status:status];
        });
    });

    [self probeUntilReady];
}

- (void)probeUntilReady {
    NSInteger port = self.port;
    __weak typeof(self) weakSelf = self;
    dispatch_async(_probeQueue, ^{
        for (NSInteger attempt = 0; attempt < 300; attempt++) {
            if (![weakSelf isRunning] && ![weakSelf isStarting]) { return; }
            if ([weakSelf canConnectToPort:port]) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (weakSelf && [weakSelf isStarting]) {
                        NSLog(@"Yakushi: server ready on port %ld", (long)port);
                        [weakSelf markReady];
                    }
                });
                return;
            }
            usleep(200 * 1000);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (weakSelf && [weakSelf isStarting]) {
                NSLog(@"Yakushi: server did not become ready in time");
                [weakSelf setState:YKServerStateFailed];
            }
        });
    });
}

- (void)markReady {
    _restartAttempts = 0;
    self.state = YKServerStateRunning;
}

- (BOOL)canConnectToPort:(NSInteger)port {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) { return NO; }
    struct timeval timeout = { .tv_sec = 0, .tv_usec = 300 * 1000 };
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    BOOL ok = connect(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0;
    close(fd);
    return ok;
}

- (void)childExited:(pid_t)pid status:(int)status {
    if (pid != _pid) { return; }
    _pid = 0;
    int code = WIFEXITED(status) ? WEXITSTATUS(status) : -1;
    int signalNumber = WIFSIGNALED(status) ? WTERMSIG(status) : 0;
    NSLog(@"Yakushi: server exited code=%d signal=%d intentional=%d", code, signalNumber, _stopping);

    if (_stopping) {
        _stopping = NO;
        self.state = YKServerStateStopped;
        return;
    }

    self.state = YKServerStateFailed;
    if (_restartAttempts < 3) {
        _restartAttempts++;
        NSLog(@"Yakushi: restarting server (attempt %ld)", (long)_restartAttempts);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            if (self.state == YKServerStateFailed && self->_pid == 0) {
                [self start];
            }
        });
    }
}

- (void)stop {
    if (_pid <= 0) {
        self.state = YKServerStateStopped;
        return;
    }
    _stopping = YES;
    pid_t pid = _pid;
    kill(pid, SIGTERM);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        for (int i = 0; i < 50; i++) {
            if (waitpid(pid, NULL, WNOHANG) == pid) { return; }
            usleep(100 * 1000);
        }
        kill(pid, SIGKILL);
    });
}

- (void)reloadExtensionsWithCompletion:(void (^)(BOOL))completion {
    NSURL *url = [NSURL URLWithString:[self.serverURL stringByAppendingString:@"api/extensions/reload"]];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                          cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                      timeoutInterval:120];
    request.HTTPMethod = @"POST";
    [request setValue:@"Yakushi-iOS" forHTTPHeaderField:@"User-Agent"];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            BOOL ok = !error && [(NSHTTPURLResponse *)response statusCode] >= 200
                             && [(NSHTTPURLResponse *)response statusCode] <= 299;
            dispatch_async(dispatch_get_main_queue(), ^{ if (completion) { completion(ok); } });
        }];
    [task resume];
}

- (void)restart {
    if (_pid > 0) {
        [self stop];
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [weakSelf start];
        });
    } else {
        _restartAttempts = 0;
        [self start];
    }
}

- (pid_t)serverPID {
    return _pid;
}

- (BOOL)isRunning { return _state == YKServerStateRunning; }
- (BOOL)isStarting { return _state == YKServerStateStarting; }

#pragma mark - URLs

- (NSString *)serverURL {
    return [NSString stringWithFormat:@"http://127.0.0.1:%ld/", (long)self.port];
}

- (NSString *)lanAddress {
    struct ifaddrs *interfaces = NULL;
    if (getifaddrs(&interfaces) != 0) { return nil; }
    NSString *address = nil;
    for (struct ifaddrs *ifa = interfaces; ifa; ifa = ifa->ifa_next) {
        if (!ifa->ifa_addr || ifa->ifa_addr->sa_family != AF_INET) { continue; }
        NSString *name = [NSString stringWithUTF8String:ifa->ifa_name];
        if (![name hasPrefix:@"en"]) { continue; }
        char buffer[INET_ADDRSTRLEN] = {0};
        struct sockaddr_in *addr = (struct sockaddr_in *)ifa->ifa_addr;
        if (inet_ntop(AF_INET, &addr->sin_addr, buffer, sizeof(buffer))) {
            address = [NSString stringWithUTF8String:buffer];
            break;
        }
    }
    freeifaddrs(interfaces);
    return address;
}

- (NSString *)lanURL {
    NSString *address = [self lanAddress];
    if (!address.length) { return nil; }
    return [NSString stringWithFormat:@"http://%@:%ld/", address, (long)self.port];
}

#pragma mark - Log

- (NSString *)logTailWithMaximumLength:(NSUInteger)maximumLength {
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:self.logPath];
    if (!handle) { return @""; }
    unsigned long long size = [handle seekToEndOfFile];
    unsigned long long start = size > maximumLength ? size - maximumLength : 0;
    [handle seekToFileOffset:start];
    NSData *data = [handle readDataToEndOfFile];
    [handle closeFile];
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text) {
        text = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding] ?: @"";
    }
    return text;
}

- (void)clearLog {
    [[NSFileManager defaultManager] removeItemAtPath:self.logPath error:nil];
}

#pragma mark - Reset

- (void)resetServerData {
    BOOL wasRunning = [self isRunning] || [self isStarting];
    [self stop];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray<NSString *> *victims = @[@"tanoshi.db", @"tanoshi.db-shm", @"tanoshi.db-wal", @"manga", @"downloads", @"cache"];
    for (NSString *name in victims) {
        [fm removeItemAtPath:[self.dataDirectory stringByAppendingPathComponent:name] error:nil];
    }
    for (NSString *name in [fm contentsOfDirectoryAtPath:self.pluginsDirectory error:nil]) {
        [fm removeItemAtPath:[self.pluginsDirectory stringByAppendingPathComponent:name] error:nil];
    }
    [self ensureDirectories];
    _restartAttempts = 0;
    if (wasRunning) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [self start]; });
    }
}

#pragma mark - Preferences

- (BOOL)keepAliveInBackground {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults objectForKey:YKKeepAliveDefaultsKey] == nil) { return YES; }
    return [defaults boolForKey:YKKeepAliveDefaultsKey];
}

- (void)setKeepAliveInBackground:(BOOL)enabled {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:YKKeepAliveDefaultsKey];
}

@end
