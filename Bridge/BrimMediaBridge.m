// BrimMediaBridge — streams system-wide Now Playing information as JSON lines.
//
// Since macOS 15.4, MediaRemote only answers Now Playing queries from processes with an
// Apple entitlement. /usr/bin/perl is one of them, so media-bridge.pl loads this library
// into it and calls `brim_stream`, which never returns.
//
// Protocol
//   stdout: one JSON object per line.
//     {"type":"ready"}
//     {"type":"nowPlaying","isPlaying":true,"title":…,"artist":…,"album":…,
//      "duration":…,"elapsed":…,"rate":…,"timestamp":<unix>,"artworkHash":…,
//      "artwork":<base64, only when it changed>,"bundleIdentifier":…}
//     {"type":"nowPlaying","empty":true}
//     {"type":"error","message":…}
//   stdin: one command per line.
//     cmd <MRCommand number>    e.g. "cmd 2" toggles play/pause
//     seek <seconds>
//     refresh                   re-sends everything, artwork included
//   Closing stdin ends the process, so the bridge never outlives Brim.

#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <signal.h>
#include <stdio.h>
#include <unistd.h>

typedef void (*MRRegisterFn)(dispatch_queue_t);
typedef void (*MRGetInfoFn)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*MRGetIsPlayingFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*MRGetClientFn)(dispatch_queue_t, void (^)(id));
typedef CFStringRef (*MRClientStringFn)(id);
typedef Boolean (*MRSendCommandFn)(uint32_t, CFDictionaryRef);
typedef void (*MRSetElapsedFn)(double);

static struct {
    MRRegisterFn registerForNotifications;
    MRGetInfoFn getInfo;
    MRGetIsPlayingFn getIsPlaying;
    MRGetClientFn getClient;
    MRClientStringFn clientBundleIdentifier;
    MRClientStringFn clientParentBundleIdentifier;
    MRSendCommandFn sendCommand;
    MRSetElapsedFn setElapsed;
    void *handle;
} MR;

static NSString *lastArtworkHash;
static dispatch_block_t pendingEmit;
static dispatch_source_t stdinSource;
static NSMutableData *stdinBuffer;

static NSString *MRConstant(const char *name) {
    CFStringRef *symbol = (CFStringRef *)dlsym(MR.handle, name);
    if (symbol && *symbol) return (__bridge NSString *)*symbol;
    return [NSString stringWithUTF8String:name];
}

static BOOL loadMediaRemote(void) {
    MR.handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    if (!MR.handle) return NO;
    MR.registerForNotifications = (MRRegisterFn)dlsym(MR.handle, "MRMediaRemoteRegisterForNowPlayingNotifications");
    MR.getInfo = (MRGetInfoFn)dlsym(MR.handle, "MRMediaRemoteGetNowPlayingInfo");
    MR.getIsPlaying = (MRGetIsPlayingFn)dlsym(MR.handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    MR.getClient = (MRGetClientFn)dlsym(MR.handle, "MRMediaRemoteGetNowPlayingClient");
    MR.clientBundleIdentifier = (MRClientStringFn)dlsym(MR.handle, "MRNowPlayingClientGetBundleIdentifier");
    MR.clientParentBundleIdentifier = (MRClientStringFn)dlsym(MR.handle, "MRNowPlayingClientGetParentAppBundleIdentifier");
    MR.sendCommand = (MRSendCommandFn)dlsym(MR.handle, "MRMediaRemoteSendCommand");
    MR.setElapsed = (MRSetElapsedFn)dlsym(MR.handle, "MRMediaRemoteSetElapsedTime");
    return MR.registerForNotifications && MR.getInfo && MR.getIsPlaying;
}

static void emit(NSDictionary *payload) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
    if (!data) return;
    fwrite(data.bytes, 1, data.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

// FNV-1a over the whole image, so two covers of equal size never collide by accident.
static NSString *hashData(NSData *data) {
    uint64_t hash = 1469598103934665603ULL;
    const uint8_t *bytes = data.bytes;
    for (NSUInteger i = 0; i < data.length; i++) {
        hash ^= bytes[i];
        hash *= 1099511628211ULL;
    }
    return [NSString stringWithFormat:@"%lx-%016llx", (unsigned long)data.length, hash];
}

static id stringValue(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

static id numberValue(id value) {
    return [value isKindOfClass:NSNumber.class] ? value : nil;
}

static void emitSnapshot(NSDictionary *info, BOOL playing, NSString *bundleIdentifier) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    out[@"type"] = @"nowPlaying";
    out[@"isPlaying"] = @(playing);
    if (info.count == 0) {
        out[@"empty"] = @YES;
        lastArtworkHash = nil;
        emit(out);
        return;
    }

    out[@"title"] = stringValue(info[MRConstant("kMRMediaRemoteNowPlayingInfoTitle")]);
    out[@"artist"] = stringValue(info[MRConstant("kMRMediaRemoteNowPlayingInfoArtist")]);
    out[@"album"] = stringValue(info[MRConstant("kMRMediaRemoteNowPlayingInfoAlbum")]);
    out[@"duration"] = numberValue(info[MRConstant("kMRMediaRemoteNowPlayingInfoDuration")]);
    out[@"elapsed"] = numberValue(info[MRConstant("kMRMediaRemoteNowPlayingInfoElapsedTime")]);
    out[@"rate"] = numberValue(info[MRConstant("kMRMediaRemoteNowPlayingInfoPlaybackRate")]);
    out[@"shuffleMode"] = numberValue(info[MRConstant("kMRMediaRemoteNowPlayingInfoShuffleMode")]);
    out[@"repeatMode"] = numberValue(info[MRConstant("kMRMediaRemoteNowPlayingInfoRepeatMode")]);
    if (bundleIdentifier.length) out[@"bundleIdentifier"] = bundleIdentifier;

    id timestamp = info[MRConstant("kMRMediaRemoteNowPlayingInfoTimestamp")];
    NSTimeInterval stamp = [timestamp isKindOfClass:NSDate.class]
        ? [(NSDate *)timestamp timeIntervalSince1970]
        : [NSDate date].timeIntervalSince1970;
    out[@"timestamp"] = @(stamp);

    id artwork = info[MRConstant("kMRMediaRemoteNowPlayingInfoArtworkData")];
    if ([artwork isKindOfClass:NSData.class] && [(NSData *)artwork length] > 0) {
        NSString *hash = hashData(artwork);
        out[@"artworkHash"] = hash;
        if (![hash isEqualToString:lastArtworkHash]) {
            out[@"artwork"] = [(NSData *)artwork base64EncodedStringWithOptions:0];
            lastArtworkHash = hash;
        }
    } else {
        lastArtworkHash = nil;
    }
    emit(out);
}

static void fetchAndEmit(void) {
    dispatch_queue_t queue = dispatch_get_main_queue();
    MR.getInfo(queue, ^(CFDictionaryRef infoRef) {
        NSDictionary *info = infoRef ? [(__bridge NSDictionary *)infoRef copy] : @{};
        MR.getIsPlaying(queue, ^(Boolean playing) {
            if (!MR.getClient || !MR.clientBundleIdentifier) {
                emitSnapshot(info, playing, nil);
                return;
            }
            MR.getClient(queue, ^(id client) {
                NSString *bundle = nil;
                if (client) {
                    // Web players report their browser as the parent app.
                    if (MR.clientParentBundleIdentifier) bundle = (__bridge NSString *)MR.clientParentBundleIdentifier(client);
                    if (!bundle.length) bundle = (__bridge NSString *)MR.clientBundleIdentifier(client);
                }
                emitSnapshot(info, playing, bundle);
            });
        });
    });
}

// Coalesces bursts of notifications (a track change fires several) into one message.
static void scheduleEmit(double delaySeconds) {
    if (pendingEmit) dispatch_block_cancel(pendingEmit);
    pendingEmit = dispatch_block_create(0, ^{ fetchAndEmit(); });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delaySeconds * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), pendingEmit);
}

static void handleCommand(NSString *line) {
    NSArray<NSString *> *parts = [line componentsSeparatedByString:@" "];
    NSString *verb = parts.firstObject;
    if ([verb isEqualToString:@"cmd"] && parts.count > 1 && MR.sendCommand) {
        MR.sendCommand((uint32_t)parts[1].intValue, NULL);
        scheduleEmit(0.15);
    } else if ([verb isEqualToString:@"seek"] && parts.count > 1 && MR.setElapsed) {
        MR.setElapsed(parts[1].doubleValue);
        scheduleEmit(0.2);
    } else if ([verb isEqualToString:@"refresh"]) {
        lastArtworkHash = nil;
        scheduleEmit(0);
    }
}

static void startReadingCommands(void) {
    stdinBuffer = [NSMutableData data];
    stdinSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(stdinSource, ^{
        char chunk[1024];
        ssize_t count = read(STDIN_FILENO, chunk, sizeof chunk);
        if (count <= 0) exit(0); // Brim went away.
        [stdinBuffer appendBytes:chunk length:(NSUInteger)count];
        while (YES) {
            NSRange newline = [stdinBuffer rangeOfData:[NSData dataWithBytes:"\n" length:1]
                                               options:0
                                                 range:NSMakeRange(0, stdinBuffer.length)];
            if (newline.location == NSNotFound) break;
            NSData *lineData = [stdinBuffer subdataWithRange:NSMakeRange(0, newline.location)];
            [stdinBuffer replaceBytesInRange:NSMakeRange(0, newline.location + 1) withBytes:NULL length:0];
            NSString *line = [[NSString alloc] initWithData:lineData encoding:NSUTF8StringEncoding];
            line = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (line.length) handleCommand(line);
        }
    });
    dispatch_resume(stdinSource);
}

// Called from perl as an XSUB. The perl interpreter and CV arguments are ignored.
__attribute__((visibility("default")))
void brim_stream(void *interpreter, void *cv) {
    (void)interpreter;
    (void)cv;
    @autoreleasepool {
        signal(SIGPIPE, SIG_DFL);
        if (!loadMediaRemote()) {
            emit(@{ @"type": @"error", @"message": @"MediaRemote is unavailable on this system" });
            exit(2);
        }

        MR.registerForNotifications(dispatch_get_main_queue());
        NSArray<NSString *> *names = @[
            MRConstant("kMRMediaRemoteNowPlayingInfoDidChangeNotification"),
            MRConstant("kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification"),
            MRConstant("kMRMediaRemoteNowPlayingApplicationDidChangeNotification"),
            MRConstant("kMRMediaRemoteNowPlayingApplicationClientStateDidChange"),
        ];
        for (NSString *name in names) {
            [NSNotificationCenter.defaultCenter addObserverForName:name
                                                            object:nil
                                                             queue:nil
                                                        usingBlock:^(NSNotification *note) {
                (void)note;
                scheduleEmit(0.06);
            }];
        }

        startReadingCommands();
        emit(@{ @"type": @"ready" });
        fetchAndEmit();
        CFRunLoopRun();
    }
}
