#import "QuotaClient.h"
#import "TouchStrip.h"
#import <signal.h>

static NSString *Percent(QuotaReading *reading) {
    if (!reading.windows.count) return @"—";
    return [NSString stringWithFormat:@"%ld%%", (long)reading.windows.firstObject.remaining];
}

@interface QuotaApp : NSObject <NSApplicationDelegate>
@end

@implementation QuotaApp {
    TouchStrip *_strip;
    NSStatusItem *_statusItem;
    QuotaReading *_codex;
    QuotaReading *_cursor;
    NSDateFormatter *_dateFormatter;
    NSTimer *_timer;
    BOOL _refreshing;
    BOOL _stripAvailable;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    _codex = [QuotaReading empty];
    _cursor = [QuotaReading empty];
    _dateFormatter = [NSDateFormatter new];
    _dateFormatter.dateFormat = @"M/d HH:mm";
    _strip = [[TouchStrip alloc] initWithTarget:self action:@selector(openTouchBarDetails:)];
    [_strip updateCodex:@"—" stale:NO cursor:@"—" stale:NO];
    _stripAvailable = [_strip registerItem];

    _statusItem = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    _statusItem.button.image = [NSImage imageWithSystemSymbolName:@"chart.bar.xaxis"
                                       accessibilityDescription:@"Touch Bar 额度"];
    [self render];
    _timer = [NSTimer timerWithTimeInterval:300 target:self selector:@selector(refresh:)
                                  userInfo:nil repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(refresh:)
                                                          name:NSWorkspaceDidWakeNotification object:nil];
    [self refresh:nil];
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [_timer invalidate];
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    [_strip removeItem];
}

- (void)refresh:(id)sender {
    if (_refreshing) return;
    _refreshing = YES;
    [self render];

    dispatch_group_t refresh = dispatch_group_create();
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_UTILITY, 0);
    __block QuotaReading *codex;
    __block QuotaReading *cursor;
    dispatch_group_async(refresh, queue, ^{ codex = FetchCodexQuota(); });
    dispatch_group_async(refresh, queue, ^{ cursor = FetchCursorQuota(); });
    dispatch_group_notify(refresh, dispatch_get_main_queue(), ^{
        self->_codex = [self->_codex afterRefresh:codex];
        self->_cursor = [self->_cursor afterRefresh:cursor];
        self->_refreshing = NO;
        [self render];
    });
}

- (NSArray<NSString *> *)detailsFor:(QuotaReading *)reading provider:(NSString *)provider {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (QuotaWindow *window in reading.windows) {
        NSString *text = [NSString stringWithFormat:@"%@ %ld%%", window.label, (long)window.remaining];
        if (window.resetsAt) {
            text = [text stringByAppendingFormat:@" · %@ 重置", [_dateFormatter stringFromDate:window.resetsAt]];
        }
        [lines addObject:text];
    }
    if (reading.updatedAt) {
        NSString *time = [_dateFormatter stringFromDate:reading.updatedAt];
        [lines addObject:[NSString stringWithFormat:@"%@ · %@",
                          reading.stale ? @"更新失败，上次成功" : @"已更新", time]];
    } else if (_refreshing) {
        [lines addObject:@"正在读取额度…"];
    } else {
        [lines addObject:[NSString stringWithFormat:@"额度暂不可用，请检查 %@ 登录或网络", provider]];
    }
    return lines;
}

- (void)render {
    [_strip updateCodex:Percent(_codex) stale:_codex.stale cursor:Percent(_cursor) stale:_cursor.stale];
    NSMenu *menu = [NSMenu new];
    menu.autoenablesItems = NO;
    for (NSString *provider in @[@"Codex", @"Cursor"]) {
        QuotaReading *reading = [provider isEqualToString:@"Codex"] ? _codex : _cursor;
        NSMenuItem *header = [menu addItemWithTitle:provider action:NULL keyEquivalent:@""];
        header.enabled = NO;
        for (NSString *line in [self detailsFor:reading provider:provider]) {
            NSMenuItem *item = [menu addItemWithTitle:line action:NULL keyEquivalent:@""];
            item.indentationLevel = 1;
            item.enabled = NO;
        }
        [menu addItem:NSMenuItem.separatorItem];
    }
    if (!_stripAvailable) {
        NSMenuItem *warning = [menu addItemWithTitle:@"此 macOS 无法注册 Touch Bar 按钮" action:NULL keyEquivalent:@""];
        warning.enabled = NO;
        [menu addItem:NSMenuItem.separatorItem];
    }
    NSMenuItem *refresh = [menu addItemWithTitle:_refreshing ? @"正在刷新…" : @"立即刷新"
                                        action:@selector(refresh:) keyEquivalent:@"r"];
    refresh.target = self;
    refresh.enabled = !_refreshing;
    [menu addItemWithTitle:@"退出 Touch Bar 额度" action:@selector(terminate:) keyEquivalent:@"q"].target = NSApp;
    _statusItem.menu = menu;
}

- (void)openTouchBarDetails:(id)sender {
    if (![_strip presentDetailsForCodex:_codex cursor:_cursor dateFormat:_dateFormatter refreshing:_refreshing]) {
        [_statusItem.button performClick:nil];
    }
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        signal(SIGPIPE, SIG_IGN);
        if (argc == 2 && strcmp(argv[1], "--check") == 0) {
            QuotaReading *codex = FetchCodexQuota();
            QuotaReading *cursor = FetchCursorQuota();
            printf("Codex: %s (%lu)\nCursor: %s (%lu)\n",
                   codex ? "OK" : "unavailable", (unsigned long)codex.windows.count,
                   cursor ? "OK" : "unavailable", (unsigned long)cursor.windows.count);
            return codex && cursor ? 0 : 1;
        }
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        QuotaApp *app = [QuotaApp new];
        NSApp.delegate = app;
        [NSApp run];
    }
    return 0;
}
