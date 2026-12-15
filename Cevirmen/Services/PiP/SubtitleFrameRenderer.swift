import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import UIKit

/// Renders real-time cinema-styled subtitles into widescreen BGRA `CMSampleBuffer` frames
/// for native iOS Picture-in-Picture (`AVSampleBufferDisplayLayer`).
final class SubtitleFrameRenderer {
    let canvasSize = CGSize(width: 960, height: 270)
    private var pixelBufferPool: CVPixelBufferPool?

    init() {
        createPixelBufferPool()
    }

    private func createPixelBufferPool() {
        let poolAttributes: [CFString: Any] = [
            kCVPixelBufferPoolMinimumBufferCountKey: 3
        ]
        let bufferAttributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey: Int(canvasSize.width),
            kCVPixelBufferHeightKey: Int(canvasSize.height),
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]

        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(
            kCFAllocatorDefault,
            poolAttributes as CFDictionary,
            bufferAttributes as CFDictionary,
            &pool
        )
        self.pixelBufferPool = pool
    }

    func renderSampleBuffer(
        translatedText: String,
        originalText: String,
        detectedLanguage: String,
        targetLanguage: String,
        engineBadge: String,
        style: SubtitleStyleConfig,
        fadeAlpha: CGFloat,
        presentationTime: CMTime
    ) -> CMSampleBuffer? {
        guard let pixelBuffer = obtainPixelBuffer() else { return nil }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        guard let ctx = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        // Flip to UIKit top-left coordinate system so NSAttributedString draws upright
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        UIGraphicsPushContext(ctx)
        drawCinemaSubtitleFrame(
            in: CGRect(x: 0, y: 0, width: width, height: height),
            ctx: ctx,
            translatedText: translatedText,
            originalText: originalText,
            detectedLanguage: detectedLanguage,
            targetLanguage: targetLanguage,
            engineBadge: engineBadge,
            style: style,
            fadeAlpha: max(0.0, min(1.0, fadeAlpha))
        )
        UIGraphicsPopContext()

        return makeSampleBuffer(from: pixelBuffer, presentationTime: presentationTime)
    }

    private func drawCinemaSubtitleFrame(
        in rect: CGRect,
        ctx: CGContext,
        translatedText: String,
        originalText: String,
        detectedLanguage: String,
        targetLanguage: String,
        engineBadge: String,
        style: SubtitleStyleConfig,
        fadeAlpha: CGFloat
    ) {
        // Base PiP background (always dark cinema slate so floating bar blends over any video)
        let baseBG: UIColor
        switch style.backgroundStyle {
        case .classicCinema:
            baseBG = UIColor(red: 0.02, green: 0.02, blue: 0.03, alpha: 1.0)
        case .transparent:
            baseBG = UIColor(red: 0.043, green: 0.051, blue: 0.071, alpha: 0.92)
        case .translucentBox, .outlinedText:
            baseBG = UIColor(red: 0.043, green: 0.051, blue: 0.071, alpha: 1.0)
        }
        baseBG.setFill()
        ctx.fill(rect)

        // Subtle cinema card border & inner panel for translucentBox / classicCinema
        if style.backgroundStyle == .translucentBox {
            let panelRect = rect.insetBy(dx: 14, dy: 12)
            let path = UIBezierPath(roundedRect: panelRect, cornerRadius: 22)
            UIColor(red: 0.085, green: 0.11, blue: 0.165, alpha: 0.92).setFill()
            path.fill()
            UIColor(red: 0.176, green: 0.831, blue: 0.749, alpha: 0.28).setStroke()
            path.lineWidth = 2.0
            path.stroke()
        } else if style.backgroundStyle == .classicCinema {
            let barTop = CGRect(x: 0, y: 0, width: rect.width, height: 6)
            let barBottom = CGRect(x: 0, y: rect.height - 6, width: rect.width, height: 6)
            UIColor(red: 0.984, green: 0.749, blue: 0.141, alpha: 0.55).setFill()
            ctx.fill(barTop)
            ctx.fill(barBottom)
        }

        // Top compact live status header
        let headerY: CGFloat = 22
        let dotRect = CGRect(x: 34, y: headerY + 5, width: 12, height: 12)
        UIColor(red: 0.176, green: 0.831, blue: 0.749, alpha: 1.0).setFill()
        ctx.fillEllipse(in: dotRect)

        let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 18, weight: .semibold),
            .foregroundColor: UIColor(red: 0.58, green: 0.64, blue: 0.72, alpha: 1.0)
        ]
        let statusTitle = "ÇEVİRMEN CANLI  •  \(detectedLanguage) → \(targetLanguage)  •  \(engineBadge)"
        (statusTitle as NSString).draw(at: CGPoint(x: 56, y: headerY), withAttributes: badgeAttrs)

        // Apply fade alpha to subtitle text layer
        ctx.saveGState()
        ctx.setAlpha(fadeAlpha)

        let horizontalInset: CGFloat = 38
        let maxWidth = rect.width - horizontalInset * 2
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.lineSpacing = 4

        let showDual = style.showDualSubtitles
            && !originalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && originalText.trimmingCharacters(in: .whitespacesAndNewlines) != translatedText.trimmingCharacters(in: .whitespacesAndNewlines)

        let scaledFontSize = CGFloat(style.fontSize) * 1.48
        let mainFont = UIFont.systemFont(ofSize: scaledFontSize, weight: style.fontWeight.uiKitWeight)

        let displayTranslated = translatedText.isEmpty ? "Ses bekleniyor — video oynatmaya başlayın..." : translatedText
        let effectiveColor: UIColor = translatedText.isEmpty
            ? UIColor(red: 0.58, green: 0.64, blue: 0.72, alpha: 0.9)
            : (style.backgroundStyle == .classicCinema && style.textColorHex == SubtitleColorPreset.pureWhite.rawValue
                ? UIColor(red: 0.992, green: 0.88, blue: 0.28, alpha: 1.0)
                : style.uiTextColor)

        var currentY: CGFloat = showDual ? 62 : 76

        if showDual {
            let origFont = UIFont.systemFont(ofSize: max(18, scaledFontSize * 0.62), weight: .medium)
            let origParagraph = NSMutableParagraphStyle()
            origParagraph.alignment = .center
            origParagraph.lineBreakMode = .byTruncatingTail

            let origAttrs: [NSAttributedString.Key: Any] = [
                .font: origFont,
                .foregroundColor: UIColor(red: 0.68, green: 0.75, blue: 0.85, alpha: 0.9),
                .paragraphStyle: origParagraph
            ]
            let origRect = CGRect(x: horizontalInset, y: currentY, width: maxWidth, height: 34)
            (originalText as NSString).draw(
                with: origRect,
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: origAttrs,
                context: nil
            )
            currentY += 40
        }

        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.95)
        shadow.shadowOffset = CGSize(width: 0, height: 2)
        shadow.shadowBlurRadius = style.backgroundStyle == .transparent ? 8 : 4

        var mainAttrs: [NSAttributedString.Key: Any] = [
            .font: mainFont,
            .foregroundColor: effectiveColor,
            .paragraphStyle: paragraph,
            .shadow: shadow
        ]

        if style.backgroundStyle == .outlinedText {
            mainAttrs[.strokeColor] = UIColor.black
            mainAttrs[.strokeWidth] = -4.5
        }

        let lineHeight = mainFont.lineHeight + 5
        let allowedLines = CGFloat(max(1, min(3, style.maxVisibleLines)))
        let availableHeight = min(rect.height - currentY - 18, lineHeight * allowedLines)
        let textRect = CGRect(x: horizontalInset, y: currentY, width: maxWidth, height: max(44, availableHeight))

        (displayTranslated as NSString).draw(
            with: textRect,
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: mainAttrs,
            context: nil
        )

        ctx.restoreGState()
    }

    private func obtainPixelBuffer() -> CVPixelBuffer? {
        if let pool = pixelBufferPool {
            var buffer: CVPixelBuffer?
            if CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess {
                return buffer
            }
        }
        var fallback: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]
        CVPixelBufferCreate(
            kCFAllocatorDefault,
            Int(canvasSize.width),
            Int(canvasSize.height),
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &fallback
        )
        return fallback
    }

    private func makeSampleBuffer(from pixelBuffer: CVPixelBuffer, presentationTime: CMTime) -> CMSampleBuffer? {
        var formatDescription: CMVideoFormatDescription?
        let formatStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescription
        )
        guard formatStatus == noErr, let formatDesc = formatDescription else { return nil }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: presentationTime,
            decodeTimeStamp: .invalid
        )

        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDesc,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard status == noErr, let validBuffer = sampleBuffer else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(validBuffer, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        return validBuffer
    }
}
