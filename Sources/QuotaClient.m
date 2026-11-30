#import "QuotaClient.h"
#import <errno.h>
#import <poll.h>
#import <unistd.h>

static const NSTimeInterval Timeout = 15;
static const NSUInteger OutputLimit = 512 * 1024;

static id ParseJSON(NSData *data) {
    if (!data.length) return nil;
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
}

static id Query(NSString *program, NSArray<NSString *> *arguments, BOOL rpc) {
    if (!program || ![NSFileManager.defaultManager isExecutableFileAtPath:program]) return nil;
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:program];
    task.arguments = arguments;
    task.currentDirectoryURL = [NSURL fileURLWithPath:NSHomeDirectory() isDirectory:YES];
    NSPipe *output = [NSPipe pipe];
    NSPipe *input = rpc ? [NSPipe pipe] : nil;
    task.standardOutput = output;
    task.standardError = NSFileHandle.fileHandleWithNullDevice;
    task.standardInput = input ?: (id)NSFileHandle.fileHandleWithNullDevice;
    if (![task launchAndReturnError:NULL]) return nil;

    NSFileHandle *writer = input.fileHandleForWriting;
    if (rpc) {
        NSString *initialize = @"{\"method\":\"initialize\",\"id\":1,\"params\":{\"clientInfo\":"
                               "{\"name\":\"touchbar-quota\",\"version\":\"1.0\"}}}\n";
        [writer writeData:[initialize dataUsingEncoding:NSUTF8StringEncoding] error:NULL];
    }

    NSFileHandle *reader = output.fileHandleForReading;
    struct pollfd descriptor = {.fd = reader.fileDescriptor, .events = POLLIN};
    NSMutableData *buffer = [NSMutableData data];
    NSProcessInfo *clock = NSProcessInfo.processInfo;
    NSTimeInterval deadline = clock.systemUptime + Timeout;
    id result = nil;
    BOOL reachedEOF = NO;
    while (buffer.length < OutputLimit) {
        int waitMs = (int)((deadline - clock.systemUptime) * 1000);
        if (waitMs <= 0) break;
        int ready = poll(&descriptor, 1, waitMs);
        if (ready < 0 && errno == EINTR) continue;
        if (ready <= 0) break;

        char chunk[8192];
        ssize_t length = read(descriptor.fd, chunk, sizeof(chunk));
        if (length < 0 && errno == EINTR) continue;
        if (length <= 0) {
            reachedEOF = length == 0;
            break;
        }
        [buffer appendBytes:chunk length:(NSUInteger)length];
        if (!rpc) continue;
        while (buffer.length) {
            const void *newline = memchr(buffer.bytes, '\n', buffer.length);
            if (!newline) break;
            NSUInteger lineLength = (const char *)newline - (const char *)buffer.bytes;
            id packet = ParseJSON([buffer subdataWithRange:NSMakeRange(0, lineLength)]);
            [buffer replaceBytesInRange:NSMakeRange(0, lineLength + 1) withBytes:NULL length:0];
            if (![packet isKindOfClass:NSDictionary.class]) continue;
            if ([packet[@"id"] isEqual:@1] && packet[@"result"]) {
                NSString *requests = @"{\"method\":\"initialized\"}\n"
                                     "{\"method\":\"account/rateLimits/read\",\"id\":2}\n";
                [writer writeData:[requests dataUsingEncoding:NSUTF8StringEncoding] error:NULL];
            } else if ([packet[@"id"] isEqual:@2]) {
                result = packet[@"result"];
                goto finish;
            }
        }
    }
    if (!rpc && reachedEOF && buffer.length < OutputLimit) result = ParseJSON(buffer);

finish:
    [writer closeFile];
    [reader closeFile];
    if (task.running) [task terminate];
    return result;
}

QuotaReading *FetchCodexQuota(void) {
    NSString *desktopCLI = @"/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex";
    NSString *program = [NSFileManager.defaultManager isExecutableFileAtPath:desktopCLI] ? desktopCLI : nil;
    NSArray *arguments = @[@"app-server"];
    if (!program) {
        program = @"/usr/bin/env";
        arguments = @[@"codex", @"app-server"];
    }
    return ParseCodexQuota(Query(program, arguments, YES), [NSDate date]);
}

QuotaReading *FetchCursorQuota(void) {
    NSString *program = [NSBundle.mainBundle.resourcePath
                         stringByAppendingPathComponent:@"CodexBarCLI/codexbar"];
    NSArray *arguments = @[@"usage", @"--provider", @"cursor", @"--source", @"auto",
                           @"--format", @"json", @"--json-only"];
    return ParseCursorQuota(Query(program, arguments, NO), [NSDate date]);
}
