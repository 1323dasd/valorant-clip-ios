import Foundation
import AVFoundation
import CoreImage

/// 击杀瞬间视觉特效引擎：震屏抖动 (Screen Shake) + 闪白 (Flash) + 电影级滤镜
public final class CinematicVFXEngine {
    
    private let context = CIContext(options: [.useSoftwareRenderer: false])
    
    public init() {}
    
    /// 构建带有击杀震动与闪白特效的 AVVideoComposition
    public func buildVFXVideoComposition(
        for asset: AVAsset,
        segments: [ValorantHighlightSegment],
        config: ValorantEffectConfig,
        renderSize: CGSize,
        cropRect: CGRect
    ) async throws -> AVVideoComposition {
        
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else {
            throw NSError(domain: "VFXEngine", code: -1, userInfo: [NSLocalizedDescriptionKey: "无视频轨道"])
        }
        
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let naturalSize = try await videoTrack.load(.naturalSize)
        
        let videoComposition = AVMutableVideoComposition(asset: asset) { request in
            let sourceImage = request.sourceImage.clampedToExtent()
            let currentTimeSec = CMTimeGetSeconds(request.compositionTime)
            
            var processedImage = sourceImage
            
            // 1. 应用智能 16:9 裁切
            if config.autoCropBlackBars {
                processedImage = processedImage.cropped(to: cropRect)
            }
            
            // 2. 检测当前帧是否处于击杀爆发区间
            for seg in segments where seg.isSelected {
                let killSec = CMTimeGetSeconds(seg.killTime)
                let timeDelta = currentTimeSec - killSec
                
                // 震屏区间：击杀发生后 0.0s ~ 0.25s 内进行高频阻尼震荡
                if config.enableScreenShake && timeDelta >= 0 && timeDelta <= 0.25 {
                    let progress = Float(timeDelta / 0.25)
                    let decay = 1.0 - progress // 阻尼衰减
                    let freq: Float = 35.0
                    let offsetX = sin(progress * freq * .pi) * config.shakeIntensity * 40.0 * decay
                    let offsetY = cos(progress * freq * .pi) * config.shakeIntensity * 30.0 * decay
                    
                    let shakeTransform = CGAffineTransform(translationX: CGFloat(offsetX), y: CGFloat(offsetY))
                    processedImage = processedImage.transformed(by: shakeTransform)
                }
                
                // 击杀瞬间闪白 (Flash Transition)：击杀后 0.0s ~ 0.15s
                if config.enableWhiteFlash && timeDelta >= 0 && timeDelta <= config.flashDuration {
                    let flashProgress = Float(timeDelta / config.flashDuration)
                    let flashIntensity = (1.0 - flashProgress) * 0.75 // 强度从 0.75 衰减至 0
                    
                    // 用白色滤镜覆盖混合
                    if let whiteFilter = CIFilter(name: "CIColorMonochrome") {
                        whiteFilter.setValue(processedImage, forKey: kCIInputImageKey)
                        whiteFilter.setValue(CIColor(red: 1, green: 1, blue: 1), forKey: kCIInputColorKey)
                        whiteFilter.setValue(flashIntensity, forKey: kCIInputIntensityKey)
                        if let output = whiteFilter.outputImage {
                            processedImage = output
                        }
                    }
                }
            }
            
            // 缩放到最终渲染输出分辨率
            let scaleX = renderSize.width / cropRect.width
            let scaleY = renderSize.height / cropRect.height
            let finalImage = processedImage.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            
            request.finish(with: finalImage, context: self.context)
        }
        
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: 60) // 60 FPS 高流畅度
        
        return videoComposition
    }
}
