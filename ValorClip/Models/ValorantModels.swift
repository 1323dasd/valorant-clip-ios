import Foundation
import CoreMedia

/// 无畏契约专项击杀事件类型
public enum ValorantKillType: String, CaseIterable, Identifiable {
    case normalKill = "击杀 (Normal Kill)"
    case headshot = "爆头击杀 (Headshot)"
    case multiKill = "连续击杀 (Multi Kill)"
    case ace = "团灭 (Ace 5杀)"
    
    public var id: String { rawValue }
    
    public var soundBoosterGain: Float {
        switch self {
        case .normalKill: return 1.4
        case .headshot: return 2.2
        case .multiKill: return 1.8
        case .ace: return 2.5
        }
    }
}

/// 强化后的击杀高光片段
public struct ValorantHighlightSegment: Identifiable, Equatable {
    public let id: UUID
    public var timeRange: CMTimeRange
    public var killTime: CMTime
    public var killType: ValorantKillType
    public var beatSyncTime: CMTime? // 对应卡点 BGM 的节拍瞬间
    public var isSelected: Bool
    
    public init(id: UUID = UUID(),
                timeRange: CMTimeRange,
                killTime: CMTime,
                killType: ValorantKillType = .normalKill,
                beatSyncTime: CMTime? = nil,
                isSelected: Bool = true) {
        self.id = id
        self.timeRange = timeRange
        self.killTime = killTime
        self.killType = killType
        self.beatSyncTime = beatSyncTime
        self.isSelected = isSelected
    }
}

/// 特效与剪辑参数控制
public struct ValorantEffectConfig {
    // 视觉特效
    public var enableScreenShake: Bool = true       // 击杀瞬间震屏 (Camera Shake)
    public var shakeIntensity: Float = 0.08          // 震动幅度 (0.02 ~ 0.15)
    public var enableWhiteFlash: Bool = true        // 击杀瞬间画面白闪 (Flashbang)
    public var flashDuration: Double = 0.15         // 白闪时长（秒）
    
    // 听觉增强
    public var enhanceKillSound: Bool = true        // 击杀低频与打击声重混增强
    public var bassBoostDb: Float = 6.0             // 低音强化增益
    
    // 卡点与慢放
    public var enableBeatSync: Bool = true          // 开启 BGM 自动节拍卡点
    public var slowMoOnKill: Bool = true            // 击杀瞬间慢动作
    public var slowMoScale: Float = 0.35            // 击杀慢放倍率
    public var slowMoDuration: Double = 0.8         // 慢动作持续时长
    
    // 智能裁切
    public var autoCropBlackBars: Bool = true       // 自动检测黑边与录屏状态栏并裁切为标准 16:9
    public var removeStatusBar: Bool = true         // 消除顶部灵动岛/刘海与红点
    
    public init() {}
}
