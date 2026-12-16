import Foundation
import AVFoundation
import Accelerate

/// BGM 节奏与重音瞬态 (Kick/Snare/Drop) 检测器
public final class BGMBeatDetector {
    
    public init() {}
    
    /// 分析音频能量瞬态斜率（Onset Detection），提取音乐重音节拍时间点列表
    public func detectBeats(from asset: AVAsset, minInterval: Double = 0.35) async throws -> [Double] {
        guard let audioTrack = try await asset.loadTracks(withMediaType: .audio).first else {
            return []
        }
        
        let duration = try await asset.load(.duration)
        let totalSeconds = CMTimeGetSeconds(duration)
        guard totalSeconds > 1.0 else { return [] }
        
        let reader = try AVAssetReader(asset: asset)
        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 22050.0
        ]
        
        let trackOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: outputSettings)
        reader.add(trackOutput)
        guard reader.startReading() else { return [] }
        
        var energyHistory: [Float] = []
        var timestamps: [Double] = []
        let windowSize = 2205 // 100ms
        var buffer: [Float] = []
        var processedCount: Int64 = 0
        
        while reader.status == .reading {
            if let sampleBuffer = trackOutput.copyNextSampleBuffer(),
               let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) {
                var length: Int = 0
                var dataPointer: UnsafeMutablePointer<Int8>?
                CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)
                
                if let dataPointer = dataPointer {
                    let floatCount = length / MemoryLayout<Float>.size
                    let floats = UnsafeBufferPointer(start: dataPointer.withMemoryRebound(to: Float.self, capacity: floatCount) { $0 }, count: floatCount)
                    
                    for sample in floats {
                        buffer.append(abs(sample))
                        processedCount += 1
                        
                        if buffer.count >= windowSize {
                            var rms: Float = 0
                            vDSP_rmsqv(buffer, 1, &rms, vDSP_Length(buffer.count))
                            energyHistory.append(rms)
                            timestamps.append(Double(processedCount) / 22050.0)
                            buffer.removeAll(keepingCapacity: true)
                        }
                    }
                }
            } else {
                break
            }
        }
        
        // 计算能量差分一阶导数（瞬态斜率），找出重音冲击点
        var beats: [Double] = []
        var lastBeatTime: Double = -1.0
        
        let avg = energyHistory.reduce(0, +) / Float(max(1, energyHistory.count))
        let threshold = avg * 1.5
        
        for i in 1..<energyHistory.count {
            let diff = energyHistory[i] - energyHistory[i - 1]
            let currentTime = timestamps[i]
            
            if diff > threshold * 0.4 && energyHistory[i] > threshold {
                if currentTime - lastBeatTime >= minInterval {
                    beats.append(currentTime)
                    lastBeatTime = currentTime
                }
            }
        }
        
        return beats
    }
}
