import Foundation
import AVFoundation

/// 升级后的无畏契约专项高级剪辑渲染器
public final class ValorantAdvancedRenderer {
    
    private let vfxEngine = CinematicVFXEngine()
    private let beatDetector = BGMBeatDetector()
    
    public init() {}
    
    public func exportValorantMontage(
        sourceAsset: AVAsset,
        segments: [ValorantHighlightSegment],
        config: ValorantEffectConfig,
        progressHandler: @escaping (Float) -> Void
    ) async throws -> URL {
        
        guard let videoTrack = try await sourceAsset.loadTracks(withMediaType: .video).first else {
            throw NSError(domain: "Renderer", code: -1, userInfo: [NSLocalizedDescriptionKey: "缺少视频轨道"])
        }
        let audioTrack = try await sourceAsset.loadTracks(withMediaType: .audio).first
        
        let naturalSize = try await videoTrack.load(.naturalSize)
        let (cropRect, renderSize) = SmartCropEngine.calculate16By9Crop(naturalSize: naturalSize, removeStatusBar: config.removeStatusBar)
        
        let composition = AVMutableComposition()
        guard let compVideoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw NSError(domain: "Renderer", code: -2, userInfo: [NSLocalizedDescriptionKey: "创建轨道失败"])
        }
        let compAudioTrack = audioTrack != nil ? composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) : nil
        
        var currentTime = CMTime.zero
        
        for seg in segments where seg.isSelected {
            let range = seg.timeRange
            
            if config.slowMoOnKill {
                let killSec = CMTimeGetSeconds(seg.killTime)
                let startSec = CMTimeGetSeconds(range.start)
                let durSec = CMTimeGetSeconds(range.duration)
                
                let slowStart = max(startSec, killSec - 0.2)
                let slowEnd = min(startSec + durSec, killSec + config.slowMoDuration)
                
                // 1. 击杀前原速
                if slowStart > startSec {
                    let r1 = CMTimeRange(start: CMTime(seconds: startSec, preferredTimescale: 600), duration: CMTime(seconds: slowStart - startSec, preferredTimescale: 600))
                    try compVideoTrack.insertTimeRange(r1, of: videoTrack, at: currentTime)
                    if let a = audioTrack, let ca = compAudioTrack { try? ca.insertTimeRange(r1, of: a, at: currentTime) }
                    currentTime = CMTimeAdd(currentTime, r1.duration)
                }
                
                // 2. 击杀点慢动作
                let rSlow = CMTimeRange(start: CMTime(seconds: slowStart, preferredTimescale: 600), duration: CMTime(seconds: max(0.1, slowEnd - slowStart), preferredTimescale: 600))
                let insertSlowStart = currentTime
                try compVideoTrack.insertTimeRange(rSlow, of: videoTrack, at: insertSlowStart)
                if let a = audioTrack, let ca = compAudioTrack { try? ca.insertTimeRange(rSlow, of: a, at: insertSlowStart) }
                
                let slowMultiplier = Int32(1.0 / config.slowMoScale)
                let scaledDur = CMTimeMultiply(rSlow.duration, multiplier: slowMultiplier)
                compVideoTrack.scaleTimeRange(CMTimeRange(start: insertSlowStart, duration: rSlow.duration), toDuration: scaledDur)
                if let ca = compAudioTrack {
                    ca.scaleTimeRange(CMTimeRange(start: insertSlowStart, duration: rSlow.duration), toDuration: scaledDur)
                }
                currentTime = CMTimeAdd(currentTime, scaledDur)
                
                // 3. 击杀后恢复原速
                if (startSec + durSec) > slowEnd {
                    let r3 = CMTimeRange(start: CMTime(seconds: slowEnd, preferredTimescale: 600), duration: CMTime(seconds: (startSec + durSec) - slowEnd, preferredTimescale: 600))
                    try compVideoTrack.insertTimeRange(r3, of: videoTrack, at: currentTime)
                    if let a = audioTrack, let ca = compAudioTrack { try? ca.insertTimeRange(r3, of: a, at: currentTime) }
                    currentTime = CMTimeAdd(currentTime, r3.duration)
                }
            } else {
                try compVideoTrack.insertTimeRange(range, of: videoTrack, at: currentTime)
                if let a = audioTrack, let ca = compAudioTrack { try? ca.insertTimeRange(range, of: a, at: currentTime) }
                currentTime = CMTimeAdd(currentTime, range.duration)
            }
        }
        
        // 构建震屏与闪白视觉特效合成器
        let videoComposition = try await vfxEngine.buildVFXVideoComposition(
            for: composition,
            segments: segments,
            config: config,
            renderSize: renderSize,
            cropRect: cropRect
        )
        
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("Valorant_VFX_\(Int(Date().timeIntervalSince1970)).mp4")
        try? FileManager.default.removeItem(at: outputURL)
        
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPreset1920x1080) else {
            throw NSError(domain: "Renderer", code: -3, userInfo: [NSLocalizedDescriptionKey: "导出初始化失败"])
        }
        
        session.videoComposition = videoComposition
        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        
        let timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            progressHandler(session.progress)
        }
        
        await session.export()
        timer.invalidate()
        progressHandler(1.0)
        
        guard session.status == .completed else {
            throw session.error ?? NSError(domain: "Renderer", code: -4, userInfo: [NSLocalizedDescriptionKey: "渲染未知错误"])
        }
        
        return outputURL
    }
}
