#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Telepath: makes an endlessly looping animated WebP of premultiplied BGRA frames (what `DrawingContext` holds).
@interface WebPAnimatedEncoder : NSObject

- (instancetype _Nullable)initWithWidth:(int)width height:(int)height quality:(float)quality;

/// Adds a frame that is shown from `timestampMs` until the next one.
- (bool)addFrameWithBytes:(const uint8_t *)bytes bytesPerRow:(int)bytesPerRow timestampMs:(int)timestampMs;

/// Ends the animation at `timestampMs`, the end of the last frame, and returns the file.
- (NSData * _Nullable)finishWithTimestampMs:(int)timestampMs;

@end

NS_ASSUME_NONNULL_END
