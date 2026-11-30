#import "Quota.h"

static unsigned failures;

static void Check(BOOL condition, const char *message) {
    if (!condition) {
        fprintf(stderr, "失败：%s\n", message);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        NSDate *now = [NSDate dateWithTimeIntervalSince1970:100000];
        NSDictionary *codex = @{
            @"rateLimits": @{@"primary": @{@"usedPercent": @90}},
            @"rateLimitsByLimitId": @{
                @"codex": @{
                    @"primary": @{@"usedPercent": @24, @"windowDurationMins": @300, @"resetsAt": @100060},
                    @"secondary": @{@"usedPercent": @100, @"windowDurationMins": @10080},
                },
                @"review": @{@"limitName": @"代码审查", @"primary": @{@"usedPercent": @2}},
            },
        };
        QuotaReading *reading = ParseCodexQuota(codex, now);
        Check(reading.windows.count == 3 && reading.windows[0].remaining == 76,
              "Codex 摘要优先使用 codex 额度池的短周期");
        Check(reading.windows.count == 3 && reading.windows[1].remaining == 0,
              "Codex 已用完的周额度显示为 0%");
        Check(reading.windows.count == 3 && reading.windows[2].remaining == 98 &&
              [reading.windows[2].label containsString:@"代码审查"], "Codex 附加额度池出现在详情");
        Check(reading.windows.count && [reading.windows[0].resetsAt timeIntervalSince1970] == 100060,
              "Codex 重置时间按 Unix 秒解析");
        Check(!ParseCodexQuota(@{@"rateLimits": @{@"primary": @{@"usedPercent": @YES}}}, now),
              "布尔值不应当作额度");
        Check(!ParseCodexQuota(@{@"rateLimits": @{@"primary": @{@"usedPercent": @25, @"resetsAt": @100000}}}, now),
              "已到重置时间的额度快照不作为新数据");

        NSDictionary *cursor = @{
            @"provider": @"cursor",
            @"rateWindowLabels": @{@"primary": @"Total", @"secondary": @"Cursor"},
            @"usage": @{
                @"updatedAt": @"1970-01-02T03:46:00.000Z",
                @"primary": @{@"usedPercent": @37.1, @"resetsAt": @"1970-01-02T03:55:00Z"},
                @"secondary": @{@"usedPercent": @12},
                @"extraRateWindows": @[@{@"title": @"Other Models", @"window": @{@"usedPercent": @80}}],
            },
        };
        QuotaReading *cursorReading = ParseCursorQuota(@[@{@"provider": @"codex"}, cursor], now);
        Check(cursorReading.windows.count == 3 && cursorReading.windows[0].remaining == 62,
              "Cursor 界面使用总额度，且不会把小数余额向上取整");
        Check(cursorReading.windows.count && [cursorReading.windows[0].label isEqualToString:@"套餐总额度"],
              "Cursor 总额度有清楚的中文标签");
        Check(cursorReading.windows.count &&
              [cursorReading.windows[0].resetsAt timeIntervalSince1970] == 100500,
              "Cursor 支持 ISO 8601 重置时间");
        Check([cursorReading.updatedAt timeIntervalSince1970] == 99960, "Cursor 保留源数据更新时间");
        Check(!ParseCursorQuota(@[@{@"provider": @"cursor", @"usage": @{@"primary": @{@"usedPercent": @(-20)}}}], now),
              "非法额度不显示为 100%");
        Check(!ParseCursorQuota(@[@{@"provider": @"cursor", @"error": @{@"code": @"failed"}}], now),
              "Cursor 无数据时保持未知");

        QuotaReading *sharedReset = ParseCursorQuota(@{
            @"provider": @"cursor",
            @"usage": @{
                @"primary": @{@"usedPercent": @31, @"resetsAt": @100500},
                @"secondary": @{@"usedPercent": @28, @"resetsAt": @100700},
                @"tertiary": @{@"usedPercent": @42, @"resetsAt": @100508},
                @"extraRateWindows": @[
                    @{@"title": @"附加", @"window": @{@"usedPercent": @60}},
                    @{@"title": @"其他", @"window": @{@"usedPercent": @70}},
                ],
            }
        }, now);
        NSArray<NSArray<QuotaWindow *> *> *groups = GroupQuotaWindowsByReset(sharedReset.windows);
        Check(groups.count == 3 && groups[0].count == 2 && groups[0][0].remaining == 69 &&
              groups[0][1].remaining == 58, "合并同一分钟的重置时间并保持组内顺序");
        Check(groups.count == 3 && groups[1].count == 1 && groups[1][0].remaining == 72,
              "不同的重置时间独立显示");
        Check(groups.count == 3 && groups[2].count == 2 && groups[2][0].resetsAt == nil,
              "缺少重置时间的额度仍然显示");

        QuotaReading *cached = [cursorReading afterRefresh:nil];
        Check(cached.stale && [cached.windows isEqual:cursorReading.windows] &&
              [cached.updatedAt isEqual:cursorReading.updatedAt], "刷新失败保留最后一次成功的额度和时间");
        Check(![cached afterRefresh:cursorReading].stale, "成功重试清除过期标记");
        QuotaReading *empty = [[QuotaReading empty] afterRefresh:nil];
        Check(empty.windows.count == 0 && empty.updatedAt == nil, "首次失败不虚构百分比或时间");
        if (!failures) puts("额度解析与缓存检查通过");
        return failures ? 1 : 0;
    }
}
