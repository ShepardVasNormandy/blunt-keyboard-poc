#import "Touches.h"

@interface NSObject (BluntEventSynthesis)
- (id)initForTouchAtPoint:(CGPoint)point offset:(NSTimeInterval)offset;
- (void)moveToPoint:(CGPoint)point atOffset:(NSTimeInterval)offset;
- (void)liftUpAtOffset:(NSTimeInterval)offset;
- (id)initWithName:(NSString *)name interfaceOrientation:(UIInterfaceOrientation)orientation;
- (void)addPointerEventPath:(id)path;
- (BOOL)synthesizeWithError:(NSError **)error;
@end

BOOL BluntDrag(NSArray<NSValue *> *points, NSTimeInterval duration, NSError **error) {
    Class pathClass = NSClassFromString(@"XCPointerEventPath");
    Class recordClass = NSClassFromString(@"XCSynthesizedEventRecord");
    if (!pathClass || !recordClass || points.count < 2) {
        if (error) *error = [NSError errorWithDomain:@"Blunt" code:1 userInfo:@{NSLocalizedDescriptionKey: @"This XCTest cannot synthesise a drag"}];
        return NO;
    }
    id path = [[pathClass alloc] initForTouchAtPoint:points[0].CGPointValue offset:0];
    NSTimeInterval step = duration / (points.count - 1);
    for (NSUInteger i = 1; i < points.count; i++) [path moveToPoint:points[i].CGPointValue atOffset:step * i];
    [path liftUpAtOffset:duration + 0.02];
    id record = [[recordClass alloc] initWithName:@"drag" interfaceOrientation:UIInterfaceOrientationPortrait];
    [record addPointerEventPath:path];
    return [record synthesizeWithError:error];
}
