#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

// telepath: what outgoing jpegs claim about the client that produced them (messages ▸ spoof media origin). set from
// swift (imagecompression) whenever the setting changes, since this leaf module cannot read the app's state.
// zero densities leave libjpeg's defaults alone (off). `iccProfile` is the whole app2 segment body: the identifier,
// the chunk counters and the profile, because the declared segment length is what the reader's table matches on.
// `randomizeDensity` (unknown) writes a fresh random density for every jpeg.
void telepathSetJPEGOrigin(uint8_t densityUnit, uint16_t xDensity, uint16_t yDensity, NSData * _Nullable iccProfile, BOOL randomizeDensity);

NSData * _Nullable compressJPEGData(UIImage * _Nonnull sourceImage, NSString * _Nonnull tempFilePath);
// telepath: the same encoder and progressive output, with the quality and chroma sampling the caller asks for.
NSData * _Nullable compressProgressiveJPEGData(UIImage * _Nonnull sourceImage, NSString * _Nonnull tempFilePath, int quality, BOOL disableChromaSubsampling);
NSArray<NSNumber *> * _Nonnull extractJPEGDataScans(NSData * _Nonnull data);
NSData * _Nullable compressMiniThumbnail(UIImage * _Nonnull image, CGSize size);
UIImage * _Nullable decompressImage(NSData * _Nonnull sourceData);

NSData * _Nullable compressJPEGXLData(UIImage * _Nonnull sourceImage, int quality);
UIImage * _Nullable decompressJPEGXLData(NSData * _Nonnull data);

#ifdef __cplusplus
}
#endif
