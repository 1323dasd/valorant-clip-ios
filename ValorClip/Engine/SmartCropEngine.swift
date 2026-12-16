import Foundation
import CoreGraphics
import AVFoundation

/// 针对手机录屏的智能去黑边与状态栏裁切算法
public struct SmartCropEngine {
    
    public init() {}
    
    /// 计算将手机录屏（含刘海/灵动岛红点及四周黑边）转换为标准 16:9 无黑边游戏画面所需的 Crop Rect 和 Transform
    public static func calculate16By9Crop(naturalSize: CGSize, removeStatusBar: Bool = true) -> (cropRect: CGRect, renderSize: CGSize) {
        let width = naturalSize.width
        let height = naturalSize.height
        
        guard width > 0 && height > 0 else {
            return (CGRect(x: 0, y: 0, width: 1920, height: 1080), CGSize(width: 1920, height: 1080))
        }
        
        let isLandscape = width > height
        let w = isLandscape ? width : height
        let h = isLandscape ? height : width
        
        // 手机屏幕比例通常为 19.5:9 (iPhone X~15) 甚至更高，录屏左右或上下常带有系统状态栏和红点
        var validX: CGFloat = 0
        var validY: CGFloat = 0
        var validW = w
        var validH = h
        
        if removeStatusBar {
            // 剔除顶部刘海/灵动岛与录屏红点区域（约占横屏左侧或竖屏顶部 5%~7%）
            let statusBarMargin = h * 0.055
            validY = statusBarMargin
            validH = h - (statusBarMargin * 1.8) // 同时剔除底部 Home 指示横条
        }
        
        // 目标强制对齐 16:9
        let targetAspect: CGFloat = 16.0 / 9.0
        let currentAspect = validW / validH
        
        if currentAspect > targetAspect {
            // 当前画面过宽，向中间裁切左右两侧
            let newW = validH * targetAspect
            validX += (validW - newW) / 2.0
            validW = newW
        } else {
            // 当前画面过高，向中间裁切上下两侧
            let newH = validW / targetAspect
            validY += (validH - newH) / 2.0
            validH = newH
        }
        
        let cropRect = CGRect(x: validX, y: validY, width: validW, height: validH)
        let renderSize = CGSize(width: 1920, height: 1080)
        return (cropRect, renderSize)
    }
}
