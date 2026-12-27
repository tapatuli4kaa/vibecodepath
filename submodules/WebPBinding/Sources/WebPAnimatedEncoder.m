#import <WebPBinding/WebPAnimatedEncoder.h>

#import "webp/encode.h"
#import "webp/mux.h"

@interface WebPAnimatedEncoder () {
    WebPAnimEncoder *_encoder;
    WebPConfig _config;
    int _width;
    int _height;
}

@end

@implementation WebPAnimatedEncoder

- (instancetype _Nullable)initWithWidth:(int)width height:(int)height quality:(float)quality {
    self = [super init];
    if (self != nil) {
        if (width <= 0 || height <= 0) {
            return nil;
        }
        _width = width;
        _height = height;

        if (!WebPConfigInit(&_config)) {
            return nil;
        }
        _config.lossless = 0;
        _config.quality = quality;
        _config.alpha_quality = 100;
        _config.method = 4;
        if (!WebPValidateConfig(&_config)) {
            return nil;
        }

        WebPAnimEncoderOptions options;
        if (!WebPAnimEncoderOptionsInit(&options)) {
            return nil;
        }
        options.anim_params.loop_count = 0;
        options.anim_params.bgcolor = 0x00000000;
        _encoder = WebPAnimEncoderNew(width, height, &options);
        if (_encoder == NULL) {
            return nil;
        }
    }
    return self;
}

- (void)dealloc {
    if (_encoder != NULL) {
        WebPAnimEncoderDelete(_encoder);
    }
}

- (bool)addFrameWithBytes:(const uint8_t *)bytes bytesPerRow:(int)bytesPerRow timestampMs:(int)timestampMs {
    if (_encoder == NULL) {
        return false;
    }
    WebPPicture picture;
    if (!WebPPictureInit(&picture)) {
        return false;
    }
    picture.use_argb = 1;
    picture.width = _width;
    picture.height = _height;
    if (!WebPPictureAlloc(&picture)) {
        return false;
    }
    // webp keeps straight colour, so the premultiplied one is divided by its alpha.
    for (int y = 0; y < _height; y++) {
        const uint8_t *source = bytes + (size_t)y * (size_t)bytesPerRow;
        uint32_t *target = picture.argb + (size_t)y * (size_t)picture.argb_stride;
        for (int x = 0; x < _width; x++) {
            uint32_t b = source[x * 4];
            uint32_t g = source[x * 4 + 1];
            uint32_t r = source[x * 4 + 2];
            uint32_t a = source[x * 4 + 3];
            if (a == 0) {
                target[x] = 0;
                continue;
            }
            if (a != 255) {
                r = MIN(255u, (r * 255u + a / 2u) / a);
                g = MIN(255u, (g * 255u + a / 2u) / a);
                b = MIN(255u, (b * 255u + a / 2u) / a);
            }
            target[x] = (a << 24) | (r << 16) | (g << 8) | b;
        }
    }
    int result = WebPAnimEncoderAdd(_encoder, &picture, timestampMs, &_config);
    WebPPictureFree(&picture);
    return result != 0;
}

- (NSData * _Nullable)finishWithTimestampMs:(int)timestampMs {
    if (_encoder == NULL || !WebPAnimEncoderAdd(_encoder, NULL, timestampMs, NULL)) {
        return nil;
    }
    WebPData data;
    WebPDataInit(&data);
    NSData *result = nil;
    if (WebPAnimEncoderAssemble(_encoder, &data)) {
        result = [NSData dataWithBytes:data.bytes length:data.size];
    }
    WebPDataClear(&data);
    return result;
}

@end
