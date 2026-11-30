#import <AppKit/AppKit.h>
#import "Quota.h"

@interface TouchStrip : NSObject
- (instancetype)initWithTarget:(id)target action:(SEL)action;
- (BOOL)registerItem;
- (void)removeItem;
- (void)updateCodex:(NSString *)codex stale:(BOOL)codexStale
             cursor:(NSString *)cursor stale:(BOOL)cursorStale;
- (BOOL)presentDetailsForCodex:(QuotaReading *)codex cursor:(QuotaReading *)cursor
                  dateFormat:(NSDateFormatter *)dateFormat refreshing:(BOOL)refreshing;
@end
