#import "YKJVM.h"

#ifdef YK_HAS_JVM
#import "TJRBridge.h"

@interface YKJVM ()
@property (nonatomic, assign) TJRRuntime *runtime;
@property (nonatomic, assign, readwrite, getter=isRunning) BOOL running;
@property (nonatomic, assign, readwrite, getter=isAvailable) BOOL available;
@property (nonatomic, strong) NSString *home;
@end

@implementation YKJVM

+ (instancetype)shared {
    static YKJVM *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[YKJVM alloc] init]; });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSArray *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                              NSUserDomainMask, YES);
        _home = [support.firstObject stringByAppendingPathComponent:@"JVMHome"];
        [[NSFileManager defaultManager] createDirectoryAtPath:_home
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
        _available = [self runtimeResourcesPresent];
    }
    return self;
}

- (NSString *)resourcePath:(NSString *)name {
    return [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:name];
}

- (BOOL)runtimeResourcesPresent {
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *relative in @[@"java_bundle/lib/modules",
                                 @"java_bundle/conf/security/java.security",
                                 @"tachiaz-extension-host.jar",
                                 @"tachiaz-mobile-shims.jar"]) {
        if (![fm fileExistsAtPath:[self resourcePath:relative]]) {
            NSLog(@"Yakushi: JVM runtime resource missing: %@", relative);
            return NO;
        }
    }
    return YES;
}

- (NSString *)classpath {
    NSString *bundle = NSBundle.mainBundle.bundlePath;
    NSString *compat = [bundle stringByAppendingPathComponent:@"tachiaz-compat"];
    NSArray<NSString *> *names = [[NSFileManager.defaultManager contentsOfDirectoryAtPath:compat error:nil]
                                  sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray<NSString *> *jars = [NSMutableArray array];
    for (NSString *name in names) {
        if (name.length && [name hasSuffix:@".jar"] && ![name hasPrefix:@"logback-"]) {
            [jars addObject:[compat stringByAppendingPathComponent:name]];
        }
    }
    [jars addObject:[bundle stringByAppendingPathComponent:@"tachiaz-extension-host.jar"]];
    return [jars componentsJoinedByString:@":"];
}

- (BOOL)startWithError:(NSError **)error {
    static dispatch_once_t once;
    __block BOOL success = YES;
    __block NSString *failure = nil;
    dispatch_once(&once, ^{
        if (!self.available) {
            success = NO;
            failure = @"The bundled JVM runtime is missing";
            return;
        }
        // Keep the JVM's own diagnostics: on iOS stderr is not in the system log.
        NSString *stderrLog = [self.home stringByAppendingPathComponent:@"jvm-stderr.log"];
        freopen(stderrLog.fileSystemRepresentation, "a", stderr);
        freopen(stderrLog.fileSystemRepresentation, "a", stdout);
        NSLog(@"Yakushi: JVM starting (java_home=%@, classpath entries=%lu)",
              [self resourcePath:@"java_bundle"],
              (unsigned long)[[self classpath] componentsSeparatedByString:@":"].count);
        NSArray<NSString *> *options = @[
            [@"-Xbootclasspath/a:" stringByAppendingString:[NSString stringWithFormat:@"%@:%@",
                [self resourcePath:@"tachiaz-mobile-shims.jar"],
                [self resourcePath:@"yakushi-unsafe-shims.jar"]]],
            @"--add-exports=java.base/jdk.internal.misc=ALL-UNNAMED",
            [@"-Duser.home=" stringByAppendingString:self.home],
            [@"-Duser.dir=" stringByAppendingString:self.home],
            [@"-Djava.io.tmpdir=" stringByAppendingString:NSTemporaryDirectory()],
            [@"-XX:ErrorFile=" stringByAppendingString:[self.home stringByAppendingPathComponent:@"hs_err_pid%p.log"]],
        ];
        const char **cOptions = calloc(options.count, sizeof(char *));
        for (NSUInteger i = 0; i < options.count; i++) { cOptions[i] = options[i].UTF8String; }
        char *message = NULL;
        NSString *javaHome = [self resourcePath:@"java_bundle"];
        NSString *frameworks = NSBundle.mainBundle.privateFrameworksURL.path ?: @"";
        NSString *classpath = [self classpath];
        self.runtime = tjr_runtime_create(javaHome.fileSystemRepresentation,
                                          frameworks.fileSystemRepresentation,
                                          classpath.UTF8String,
                                          cOptions, (int)options.count, &message);
        free(cOptions);
        if (self.runtime == NULL) {
            success = NO;
            failure = message ? [NSString stringWithUTF8String:message] : @"JVM failed to start";
        }
        if (message) { tjr_string_free(message); }
        self.running = success;
    });
    if (!success && error) {
        *error = [NSError errorWithDomain:@"YKJVM" code:1
                                 userInfo:@{NSLocalizedDescriptionKey: failure ?: @"JVM failed to start"}];
    }
    return success;
}

- (NSString *)dispatchJSON:(NSString *)request error:(NSError **)error {
    if (![self startWithError:error]) { return nil; }
    char *response = NULL;
    char *message = NULL;
    TJRStatus status = tjr_runtime_dispatch(self.runtime, request.UTF8String, &response, &message);
    NSString *result = response ? [NSString stringWithUTF8String:response] : nil;
    NSString *failure = message ? [NSString stringWithUTF8String:message] : nil;
    if (response) { tjr_string_free(response); }
    if (message) { tjr_string_free(message); }
    if (status != TJRStatusOK) {
        if (error) {
            *error = [NSError errorWithDomain:@"YKJVM" code:status
                                     userInfo:@{NSLocalizedDescriptionKey: failure ?: @"extension host dispatch failed"}];
        }
        return nil;
    }
    return result;
}

- (NSDictionary *)dispatchOperation:(NSString *)operation
                          arguments:(NSDictionary<NSString *, NSString *> *)arguments
                              error:(NSError **)error {
    NSMutableDictionary *request = [NSMutableDictionary dictionaryWithObject:operation forKey:@"operation"];
    if (arguments) { [request addEntriesFromDictionary:arguments]; }
    NSData *data = [NSJSONSerialization dataWithJSONObject:request options:0 error:nil];
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSString *response = [self dispatchJSON:json error:error];
    if (!response) { return nil; }
    id parsed = [NSJSONSerialization JSONObjectWithData:[response dataUsingEncoding:NSUTF8StringEncoding]
                                                options:0 error:nil];
    if (![parsed isKindOfClass:[NSDictionary class]]) {
        if (error) {
            *error = [NSError errorWithDomain:@"YKJVM" code:2
                                     userInfo:@{NSLocalizedDescriptionKey: @"invalid extension host response"}];
        }
        return nil;
    }
    return parsed;
}

@end

#else

// Stub used when the JVM runtime is not present in the build workspace.
@implementation YKJVM
+ (instancetype)shared {
    static YKJVM *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[YKJVM alloc] init]; });
    return instance;
}
- (NSString *)jvmHome { return @""; }
- (BOOL)isAvailable { return NO; }
- (BOOL)isRunning { return NO; }
- (BOOL)startWithError:(NSError **)error {
    if (error) {
        *error = [NSError errorWithDomain:@"YKJVM" code:3
                                 userInfo:@{NSLocalizedDescriptionKey: @"JVM runtime not bundled"}];
    }
    return NO;
}
- (NSString *)dispatchJSON:(NSString *)request error:(NSError **)error {
    [self startWithError:error];
    return nil;
}
- (NSDictionary *)dispatchOperation:(NSString *)operation
                          arguments:(NSDictionary<NSString *, NSString *> *)arguments
                              error:(NSError **)error {
    [self startWithError:error];
    return nil;
}
@end

#endif
