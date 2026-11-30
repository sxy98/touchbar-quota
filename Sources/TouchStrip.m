#import "TouchStrip.h"
#import <dlfcn.h>
#import <objc/message.h>
#import <string.h>

typedef void (*SetPresence)(CFStringRef, bool);
static NSString * const ItemID = @"local.touchbar-quota.control-strip";
static NSString * const DetailsID = @"local.touchbar-quota.details";
static NSString * const CloseID = @"local.touchbar-quota.close-details";

static NSArray<NSAttributedString *> *DetailColumn(NSString *title, NSString *value,
                                                   NSFont *font, NSColor *color) {
    return @[
        [[NSAttributedString alloc] initWithString:title attributes:@{
            NSFontAttributeName: [NSFont systemFontOfSize:9 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName: [NSColor colorWithWhite:0.74 alpha:1],
        }],
        [[NSAttributedString alloc] initWithString:value attributes:@{
            NSFontAttributeName: font,
            NSForegroundColorAttributeName: color,
        }],
    ];
}

static NSImage *DetailCard(QuotaReading *reading, NSImage *icon, NSString *provider,
                           NSColor *accent, NSDateFormatter *dateFormat, BOOL refreshing) {
    NSFont *numberFont = [NSFont monospacedDigitSystemFontOfSize:14 weight:NSFontWeightSemibold];
    NSFont *dateFont = [NSFont monospacedDigitSystemFontOfSize:10 weight:NSFontWeightMedium];
    NSColor *staleColor = [NSColor colorWithSRGBRed:1 green:0.77 blue:0.32 alpha:1];
    NSColor *valueColor = reading.stale ? staleColor : NSColor.whiteColor;
    NSMutableArray<NSArray<NSAttributedString *> *> *columns = [NSMutableArray array];
    NSMutableIndexSet *dividers = [NSMutableIndexSet indexSet];
    for (NSArray<QuotaWindow *> *group in GroupQuotaWindowsByReset(reading.windows)) {
        if (columns.count) [dividers addIndex:columns.count];
        for (QuotaWindow *window in group) {
            NSString *label = window.label;
            if ([label isEqualToString:@"套餐总额度"]) label = @"总额度";
            if ([label isEqualToString:@"Cursor 模型"]) label = @"自有模型";
            NSString *value = [NSString stringWithFormat:@"%ld%%", (long)window.remaining];
            [columns addObject:DetailColumn(label, value, numberFont, valueColor)];
        }
        if (group.firstObject.resetsAt) {
            NSString *reset = [dateFormat stringFromDate:group.firstObject.resetsAt];
            [columns addObject:DetailColumn(@"重置", reset, dateFont, accent)];
        }
    }
    if (reading.updatedAt) {
        [dividers addIndex:columns.count];
        NSString *label = reading.stale ? @"更新失败 · 上次成功" : @"已更新";
        [columns addObject:DetailColumn(label, [dateFormat stringFromDate:reading.updatedAt],
                                        dateFont, reading.stale ? staleColor : NSColor.whiteColor)];
    } else {
        NSString *status = refreshing ? @"正在读取" : @"额度暂不可用";
        [columns addObject:DetailColumn(status, @"—", numberFont, valueColor)];
    }

    CGFloat width = 40;
    NSMutableArray<NSNumber *> *offsets = [NSMutableArray array];
    NSMutableArray<NSString *> *accessibility = [NSMutableArray arrayWithObject:provider];
    for (NSArray<NSAttributedString *> *column in columns) {
        [offsets addObject:@(width)];
        [accessibility addObject:[NSString stringWithFormat:@"%@ %@", column[0].string, column[1].string]];
        width += MAX(48, ceil(MAX(column[0].size.width, column[1].size.width)) + 15);
    }
    NSImage *card = [NSImage imageWithSize:NSMakeSize(width, 28) flipped:NO
                             drawingHandler:^BOOL(NSRect bounds) {
        [[NSColor colorWithWhite:0.14 alpha:1] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:bounds xRadius:8 yRadius:8] fill];
        [[accent colorWithAlphaComponent:0.16] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(5, 3, 25, 22) xRadius:6 yRadius:6] fill];
        [icon drawInRect:NSMakeRect(9, 5, 17, 17)];
        for (NSUInteger index = 0; index < columns.count; index++) {
            CGFloat x = offsets[index].doubleValue;
            if ([dividers containsIndex:index]) {
                [[NSColor colorWithWhite:0.35 alpha:1] setFill];
                NSRectFill(NSMakeRect(x - 8, 5, 1, 18));
            }
            NSArray<NSAttributedString *> *column = columns[index];
            [column[0] drawAtPoint:NSMakePoint(x, 15)];
            [column[1] drawAtPoint:NSMakePoint(x, 1)];
        }
        return YES;
    }];
    card.accessibilityDescription = [accessibility componentsJoinedByString:@"，"];
    return card;
}

@interface QuotaCardItemView : NSScrubberItemView
@property (nonatomic) NSImage *card;
@end

@implementation QuotaCardItemView

- (void)setCard:(NSImage *)card {
    _card = card;
    self.accessibilityLabel = card.accessibilityDescription;
    self.needsDisplay = YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    NSSize size = self.card.size;
    NSPoint origin = NSMakePoint(floor((NSWidth(self.bounds) - size.width) / 2),
                                 floor((NSHeight(self.bounds) - size.height) / 2));
    [self.card drawAtPoint:origin fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
}

@end

@interface TouchStrip () <NSScrubberDataSource, NSScrubberFlowLayoutDelegate>
@end

@implementation TouchStrip {
    NSCustomTouchBarItem *_item;
    NSButton *_button;
    NSImage *_codexIcon;
    NSImage *_cursorIcon;
    void *_framework;
    SetPresence _setPresence;
    NSTouchBar *_detailsBar;
    NSArray<NSImage *> *_details;
}

- (instancetype)initWithTarget:(id)target action:(SEL)action {
    self = [super init];
    if (self) {
        _codexIcon = [[NSImage alloc] initWithContentsOfFile:
            @"/Applications/ChatGPT.app/Contents/Resources/icon-codex-dark-color.png"];
        _codexIcon = _codexIcon ?: [NSImage imageWithSystemSymbolName:@"terminal.fill" accessibilityDescription:nil];
        _cursorIcon = [[NSImage alloc] initWithContentsOfFile:
            @"/Applications/Cursor.app/Contents/Resources/Cursor.icns"];
        _cursorIcon = _cursorIcon ?: [NSImage imageWithSystemSymbolName:@"cursorarrow" accessibilityDescription:nil];
        _button = [NSButton buttonWithImage:[NSImage new] target:target action:action];
        _button.bordered = NO;
        _button.imageScaling = NSImageScaleNone;
        _item = [[NSCustomTouchBarItem alloc] initWithIdentifier:ItemID];
        _item.view = _button;
    }
    return self;
}

- (BOOL)registerItem {
    SEL add = NSSelectorFromString(@"addSystemTrayItem:");
    if (!_framework) {
        _framework = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation",
                            RTLD_LAZY | RTLD_LOCAL);
    }
    if (_framework) {
        void *symbol = dlsym(_framework, "DFRElementSetControlStripPresenceForIdentifier");
        memcpy(&_setPresence, &symbol, sizeof(_setPresence));
    }
    if (!_setPresence || ![NSTouchBarItem respondsToSelector:add]) return NO;

    ((void (*)(id, SEL, id))objc_msgSend)(NSTouchBarItem.class, add, _item);
    _setPresence((__bridge CFStringRef)ItemID, true);
    return YES;
}

- (void)removeItem {
    if (!_setPresence) return;
    [self dismissDetails];
    SEL remove = NSSelectorFromString(@"removeSystemTrayItem:");
    _setPresence((__bridge CFStringRef)ItemID, false);
    if ([NSTouchBarItem respondsToSelector:remove]) {
        ((void (*)(id, SEL, id))objc_msgSend)(NSTouchBarItem.class, remove, _item);
    }
}

- (void)updateCodex:(NSString *)codex stale:(BOOL)codexStale
             cursor:(NSString *)cursor stale:(BOOL)cursorStale {
    NSImage *codexIcon = _codexIcon;
    NSImage *cursorIcon = _cursorIcon;
    NSFont *font = [NSFont monospacedDigitSystemFontOfSize:9 weight:NSFontWeightSemibold];
    NSColor *staleColor = [NSColor colorWithSRGBRed:1.0 green:0.77 blue:0.32 alpha:1.0];
    NSDictionary *codexAttributes = @{NSFontAttributeName: font,
        NSForegroundColorAttributeName: codexStale ? staleColor : NSColor.whiteColor};
    NSDictionary *cursorAttributes = @{NSFontAttributeName: font,
        NSForegroundColorAttributeName: cursorStale ? staleColor : NSColor.whiteColor};
    _button.image = [NSImage imageWithSize:NSMakeSize(52, 26) flipped:NO
                           drawingHandler:^BOOL(NSRect bounds) {
        [codexIcon drawInRect:NSMakeRect(8, 13, 11, 11)];
        [cursorIcon drawInRect:NSMakeRect(33, 13, 11, 11)];
        [codex drawAtPoint:NSMakePoint(round(13.5 - [codex sizeWithAttributes:codexAttributes].width / 2), 1)
             withAttributes:codexAttributes];
        [cursor drawAtPoint:NSMakePoint(round(38.5 - [cursor sizeWithAttributes:cursorAttributes].width / 2), 1)
              withAttributes:cursorAttributes];
        return YES;
    }];
    _button.accessibilityLabel = [NSString stringWithFormat:@"Codex %@%@，Cursor %@%@",
        codex, codexStale ? @"，上次读取" : @"", cursor, cursorStale ? @"，上次读取" : @""];
    [_button invalidateIntrinsicContentSize];
}

- (BOOL)presentDetailsForCodex:(QuotaReading *)codex cursor:(QuotaReading *)cursor
                  dateFormat:(NSDateFormatter *)dateFormat refreshing:(BOOL)refreshing {
    SEL present = NSSelectorFromString(@"presentSystemModalTouchBar:placement:systemTrayItemIdentifier:");
    if (![NSTouchBar respondsToSelector:present]) return NO;
    [self dismissDetails];
    NSColor *codexAccent = [NSColor colorWithSRGBRed:0.72 green:0.74 blue:1 alpha:1];
    NSColor *cursorAccent = [NSColor colorWithSRGBRed:0.70 green:0.87 blue:0.82 alpha:1];
    _details = @[
        DetailCard(codex, _codexIcon, @"Codex", codexAccent, dateFormat, refreshing),
        DetailCard(cursor, _cursorIcon, @"Cursor", cursorAccent, dateFormat, refreshing),
    ];
    NSScrubber *scrubber = [[NSScrubber alloc] initWithFrame:NSMakeRect(0, 0, 650, 30)];
    scrubber.mode = NSScrubberModeFree;
    scrubber.showsAdditionalContentIndicators = YES;
    NSScrubberFlowLayout *layout = [NSScrubberFlowLayout new];
    layout.itemSpacing = 8;
    scrubber.scrubberLayout = layout;
    [scrubber registerClass:QuotaCardItemView.class forItemIdentifier:DetailsID];
    scrubber.delegate = self;
    scrubber.dataSource = self;
    NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:DetailsID];
    item.view = scrubber;
    NSCustomTouchBarItem *close = [[NSCustomTouchBarItem alloc] initWithIdentifier:CloseID];
    close.view = [NSButton buttonWithTitle:@"返回" target:self action:@selector(closeDetails:)];
    _detailsBar = [NSTouchBar new];
    _detailsBar.templateItems = [NSSet setWithObjects:close, item, nil];
    _detailsBar.defaultItemIdentifiers = @[CloseID, DetailsID];
    ((void (*)(id, SEL, id, NSInteger, id))objc_msgSend)(NSTouchBar.class, present,
                                                       _detailsBar, 1, ItemID);
    if (_setPresence) _setPresence((__bridge CFStringRef)ItemID, true);
    return YES;
}

- (void)closeDetails:(id)sender {
    SEL minimize = NSSelectorFromString(@"minimizeSystemModalTouchBar:");
    if (_detailsBar && [NSTouchBar respondsToSelector:minimize]) {
        ((void (*)(id, SEL, id))objc_msgSend)(NSTouchBar.class, minimize, _detailsBar);
    } else {
        [self dismissDetails];
    }
    if (_setPresence) _setPresence((__bridge CFStringRef)ItemID, true);
}

- (NSInteger)numberOfItemsForScrubber:(NSScrubber *)scrubber {
    return (NSInteger)_details.count;
}

- (NSScrubberItemView *)scrubber:(NSScrubber *)scrubber viewForItemAtIndex:(NSInteger)index {
    QuotaCardItemView *item = [scrubber makeItemWithIdentifier:DetailsID owner:nil];
    item.card = _details[index];
    return item;
}

- (NSSize)scrubber:(NSScrubber *)scrubber layout:(NSScrubberFlowLayout *)layout sizeForItemAtIndex:(NSInteger)index {
    return NSMakeSize(_details[index].size.width + 12, 30);
}

- (void)dismissDetails {
    SEL dismiss = NSSelectorFromString(@"dismissSystemModalTouchBar:");
    if (_detailsBar && [NSTouchBar respondsToSelector:dismiss]) {
        ((void (*)(id, SEL, id))objc_msgSend)(NSTouchBar.class, dismiss, _detailsBar);
    }
    _detailsBar = nil;
}

@end
