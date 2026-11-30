#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface QuotaWindow : NSObject
@property (nonatomic, readonly) NSString *label;
@property (nonatomic, readonly) NSInteger remaining;
@property (nonatomic, readonly, nullable) NSDate *resetsAt;
@end

@interface QuotaReading : NSObject
@property (nonatomic, readonly) NSArray<QuotaWindow *> *windows;
@property (nonatomic, readonly, nullable) NSDate *updatedAt;
@property (nonatomic, readonly) BOOL stale;
+ (instancetype)empty;
- (instancetype)afterRefresh:(nullable QuotaReading *)reading;
@end

QuotaReading * _Nullable ParseCodexQuota(id response, NSDate *now);
QuotaReading * _Nullable ParseCursorQuota(id response, NSDate *now);
NSArray<NSArray<QuotaWindow *> *> *GroupQuotaWindowsByReset(NSArray<QuotaWindow *> *windows);

NS_ASSUME_NONNULL_END
