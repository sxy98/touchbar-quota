#import "Quota.h"
#import <math.h>

@interface QuotaWindow ()
@property (nonatomic, copy) NSString *label;
@property (nonatomic) NSInteger remaining;
@property (nonatomic, nullable) NSDate *resetsAt;
@end

@implementation QuotaWindow
@end

@interface QuotaReading ()
@property (nonatomic, copy) NSArray<QuotaWindow *> *windows;
@property (nonatomic, nullable) NSDate *updatedAt;
@property (nonatomic) BOOL stale;
@end

@implementation QuotaReading
+ (instancetype)empty {
    QuotaReading *reading = [self new];
    reading.windows = @[];
    return reading;
}

- (instancetype)afterRefresh:(QuotaReading *)reading {
    if (reading) return reading;
    if (!self.updatedAt || self.stale) return self;
    QuotaReading *previous = [QuotaReading new];
    previous.windows = self.windows;
    previous.updatedAt = self.updatedAt;
    previous.stale = YES;
    return previous;
}
@end

static NSDictionary *Object(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSArray *Array(id value) {
    return [value isKindOfClass:NSArray.class] ? value : @[];
}

static NSString *NonemptyString(id value) {
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static NSNumber *Number(id value) {
    if (![value isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID() ||
        !isfinite([value doubleValue])) return nil;
    return value;
}

static NSDate *Date(id value, NSISO8601DateFormatter *formatter) {
    NSNumber *timestamp = Number(value);
    if (timestamp.doubleValue > 0) return [NSDate dateWithTimeIntervalSince1970:timestamp.doubleValue];
    NSString *text = NonemptyString(value);
    if (!text) return nil;
    formatter.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
    NSDate *date = [formatter dateFromString:text];
    if (date) return date;
    formatter.formatOptions = NSISO8601DateFormatWithInternetDateTime;
    return [formatter dateFromString:text];
}

static void AppendWindow(NSMutableArray<QuotaWindow *> *windows, id rawWindow, NSString *label,
                         NSDate *now, NSISO8601DateFormatter *formatter) {
    NSDictionary *window = Object(rawWindow);
    NSNumber *usedPercent = Number(window[@"usedPercent"]);
    if (!usedPercent || usedPercent.doubleValue < 0 || usedPercent.doubleValue > 100) return;
    NSDate *reset = Date(window[@"resetsAt"], formatter);
    if (reset && [reset compare:now] != NSOrderedDescending) return;
    QuotaWindow *normalized = [QuotaWindow new];
    normalized.label = label;
    normalized.remaining = (NSInteger)floor(100 - usedPercent.doubleValue);
    normalized.resetsAt = reset;
    [windows addObject:normalized];
}

static QuotaReading *Reading(NSArray<QuotaWindow *> *windows, NSDate *updatedAt) {
    if (!windows.count) return nil;
    QuotaReading *reading = [QuotaReading new];
    reading.windows = windows;
    reading.updatedAt = updatedAt;
    return reading;
}

static void AppendCodexBucket(NSMutableArray<QuotaWindow *> *windows, NSDictionary *bucket,
                              NSString *name, NSDate *now, NSISO8601DateFormatter *formatter) {
    for (NSString *key in @[@"primary", @"secondary"]) {
        NSDictionary *window = Object(bucket[key]);
        NSInteger minutes = [Number(window[@"windowDurationMins"]) integerValue];
        NSString *period = [key isEqualToString:@"primary"] ? @"当前周期" : @"长期周期";
        if (minutes == 10080) {
            period = @"每周";
        } else if (minutes > 0 && minutes % 60 == 0) {
            period = [NSString stringWithFormat:@"%ld 小时", (long)(minutes / 60)];
        } else if (minutes > 0) {
            period = [NSString stringWithFormat:@"%ld 分钟", (long)minutes];
        }
        NSString *label = name ? [NSString stringWithFormat:@"%@ · %@", name, period] : period;
        AppendWindow(windows, window, label, now, formatter);
    }
}

QuotaReading *ParseCodexQuota(id response, NSDate *now) {
    NSDictionary *result = Object(response);
    NSDictionary *buckets = Object(result[@"rateLimitsByLimitId"]);
    NSDictionary *primary = Object(buckets[@"codex"]) ?: Object(result[@"rateLimits"]);
    NSISO8601DateFormatter *formatter = [NSISO8601DateFormatter new];
    NSMutableArray<QuotaWindow *> *windows = [NSMutableArray array];
    AppendCodexBucket(windows, primary, nil, now, formatter);
    if (windows.count == 0) return nil;
    for (NSString *key in [buckets.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSDictionary *bucket = Object(buckets[key]);
        if ([key isEqualToString:@"codex"] || [bucket isEqual:primary]) continue;
        AppendCodexBucket(windows, bucket, NonemptyString(bucket[@"limitName"]) ?: key, now, formatter);
    }
    return Reading(windows, now);
}

QuotaReading *ParseCursorQuota(id response, NSDate *now) {
    NSArray *entries = Object(response) ? @[response] : Array(response);
    for (id entry in entries) {
        NSDictionary *row = Object(entry);
        if (![row[@"provider"] isEqual:@"cursor"]) continue;
        NSDictionary *usage = Object(row[@"usage"]);
        NSDictionary *labels = Object(row[@"rateWindowLabels"]);
        NSDictionary *localized = @{
            @"Total": @"套餐总额度", @"Cursor": @"Cursor 模型", @"Third Party": @"第三方模型",
            @"Requests": @"请求额度", @"Weekly": @"每周额度",
        };
        NSISO8601DateFormatter *formatter = [NSISO8601DateFormatter new];
        NSMutableArray<QuotaWindow *> *windows = [NSMutableArray array];
        NSArray *keys = @[@"primary", @"secondary", @"tertiary"];
        NSArray *defaults = @[@"套餐额度", @"Cursor 模型", @"第三方模型"];
        for (NSUInteger index = 0; index < keys.count; index++) {
            NSString *key = keys[index];
            NSString *label = NonemptyString(labels[key]) ?: defaults[index];
            AppendWindow(windows, usage[key], localized[label] ?: label, now, formatter);
        }
        if (!windows.count) return nil;
        for (id entry in Array(usage[@"extraRateWindows"])) {
            NSDictionary *extra = Object(entry);
            NSString *title = NonemptyString(extra[@"title"]) ?: @"附加额度";
            AppendWindow(windows, extra[@"window"], localized[title] ?: title, now, formatter);
        }
        return Reading(windows, Date(usage[@"updatedAt"], formatter) ?: now);
    }
    return nil;
}

NSArray<NSArray<QuotaWindow *> *> *GroupQuotaWindowsByReset(NSArray<QuotaWindow *> *windows) {
    NSMutableArray<NSMutableArray<QuotaWindow *> *> *groups = [NSMutableArray array];
    NSMutableDictionary<NSNumber *, NSMutableArray<QuotaWindow *> *> *byMinute = [NSMutableDictionary dictionary];
    for (QuotaWindow *window in windows) {
        NSNumber *minute = window.resetsAt ? @(floor(window.resetsAt.timeIntervalSince1970 / 60)) : @(-1);
        NSMutableArray<QuotaWindow *> *group = byMinute[minute];
        if (!group) {
            group = [NSMutableArray array];
            byMinute[minute] = group;
            [groups addObject:group];
        }
        [group addObject:window];
    }
    return groups;
}
