import Foundation
import AVFoundation
import UIKit
import MozjpegBinding
// telepath: spoof media origin reads its option from TelepathFlags.
import TelegramCore
import TelepathMediaOrigin

public func scaleImageToPixelSize(image: UIImage, size: CGSize) -> UIImage? {
    UIGraphicsBeginImageContextWithOptions(size, true, 1.0)
    image.draw(in: CGRect(origin: CGPoint(), size: size), blendMode: .copy, alpha: 1.0)
    let result = UIGraphicsGetImageFromCurrentImageContext()
    UIGraphicsEndImageContext()
    
    return result
}

public func extractImageExtraScans(_ data: Data) -> [Int] {
    return extractJPEGDataScans(data).map { item in
        return item.intValue
    }
}

// telepath: encodes at the quality it is given, optionally with 4:4:4 chroma, and progressively like every jpeg the
// app sends. `compressImageToJPEG` always writes mozjpeg's fixed 72 / 4:2:0, right for photographs and wrong for
// screenshots of text (the message shot uses this).
public func compressImageToProgressiveJPEG(_ image: UIImage, quality: Int, disableChromaSubsampling: Bool, tempFilePath: String) -> Data? {
    telepathSyncMediaOrigin()
    return compressProgressiveJPEGData(image, tempFilePath, Int32(quality), disableChromaSubsampling)
}

public func compressImageToJPEG(_ image: UIImage, quality: Float, tempFilePath: String) -> Data? {
    // telepath: the header outgoing jpegs claim follows messages ▸ spoof media origin.
    telepathSyncMediaOrigin()
    if let result = compressJPEGData(image, tempFilePath) {
        return result
    }
    
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, "public.jpeg" as CFString, 1, nil) else {
        return nil
    }
    
    let options = NSMutableDictionary()
    options.setObject(quality as NSNumber, forKey: kCGImageDestinationLossyCompressionQuality as NSString)
    
    guard let cgImage = image.cgImage else {
        return nil
    }
    CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
    CGImageDestinationFinalize(destination)
    
    if data.length == 0 {
        return nil
    }
    
    return data as Data
}

public func compressImageToJPEGXL(_ image: UIImage, quality: Int) -> Data? {
    return compressJPEGXLData(image, Int32(quality))
}

public func decompressImageFromJPEGXL(data: Data) -> UIImage? {
    return decompressJPEGXLData(data)
}

@available(iOSApplicationExtension 11.0, iOS 11.0, *)
public func compressImage(_ image: UIImage, quality: Float) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, AVFileType.heic as CFString, 1, nil) else {
        return nil
    }
    
    let options = NSMutableDictionary()
    options.setObject(quality as NSNumber, forKey: kCGImageDestinationLossyCompressionQuality as NSString)
    
    guard let cgImage = image.cgImage else {
        return nil
    }
    CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
    CGImageDestinationFinalize(destination)
    
    if data.length == 0 {
        return nil
    }
    
    return data as Data
}

public enum MiniThumbnailType {
    case image
    case avatar
}

public func compressImageMiniThumbnail(_ image: UIImage, type: MiniThumbnailType = .image) -> Data? {
    switch type {
    case .image:
        return compressMiniThumbnail(image, CGSize(width: 40.0, height: 40.0))
    case .avatar:
        var size: CGFloat = 8.0
        var data = compressMiniThumbnail(image, CGSize(width: size, height: size))
        while true {
            size += 1.0
            if let candidateData = compressMiniThumbnail(image, CGSize(width: size, height: size)) {
                if candidateData.count >= 32 {
                    break
                } else {
                    data = candidateData
                }
            } else {
                break
            }
        }

        return data
    }
}

// telepath: messages ▸ spoof media origin. tells the jpeg encoder what outgoing headers should claim. an empty id, or
// one naming no available target, leaves the encoder at its defaults; unknown randomizes the jfif density for each
// jpeg without adding identifying metadata.
public func telepathApplyMediaOrigin(targetId: String) {
    if targetId == TelepathMediaOrigin.unknownTargetId {
        telepathSetJPEGOrigin(0, 0, 0, nil, true)
        return
    }
    guard let target = TelepathMediaOrigin.target(id: targetId) else {
        telepathSetJPEGOrigin(0, 0, 0, nil, false)
        return
    }
    let iccData = target.iccSegmentBody.map({ Data($0) })
    telepathSetJPEGOrigin(target.densityUnit, target.xDensity, target.yDensity, iccData, false)
}

private let telepathMediaOriginLock = NSLock()
private var telepathAppliedMediaOriginTargetId: String?

// telepath: applies TelepathFlags.mediaOriginTargetId to the encoder when it differs from what was last applied, so
// neither launch nor the settings page has to call into this module: every encode picks up the current choice.
private func telepathSyncMediaOrigin() {
    let targetId = TelepathFlags.mediaOriginTargetId
    telepathMediaOriginLock.lock()
    if telepathAppliedMediaOriginTargetId == targetId {
        telepathMediaOriginLock.unlock()
        return
    }
    telepathAppliedMediaOriginTargetId = targetId
    telepathApplyMediaOrigin(targetId: targetId)
    telepathMediaOriginLock.unlock()
}
