#import <XCTest/XCTest.h>

NS_ASSUME_NONNULL_BEGIN

/// Moves one finger through the points, in screen coordinates, then lifts it. XCUICoordinate can only drag in a
/// straight line, so this uses XCTest's own event synthesis, which is not public API.
BOOL BluntDrag(NSArray<NSValue *> *points, NSTimeInterval duration, NSError **error);

NS_ASSUME_NONNULL_END
