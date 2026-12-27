import Foundation
import CoreGraphics
import CoreImage
import Vision

/// 本机识别：用系统自带的文字识别（Vision）读出票面上的字，也在这里找二维码、条形码。全程不联网
public enum TicketOCR {
    /// 读出图里的文字（简体中文 + 英文），一个识别块一行，按从上到下、从左到右排好
    public static func recognize(_ image: CGImage) async throws -> [OCRLine] {
        try await Task.detached(priority: .userInitiated) {
            try recognizeNow(image)
        }.value
    }

    static func recognizeNow(_ image: CGImage) throws -> [OCRLine] {
        let blocks = try observations(in: image)
        // 用长文本行的倾角中位数，避免副券上的竖排小字带偏整张票。
        let angles = blocks.compactMap { block -> CGFloat? in
            guard let text = block.topCandidates(1).first?.string, text.count >= 4 else { return nil }
            return atan2((block.topRight.y - block.topLeft.y) * CGFloat(image.height),
                         (block.topRight.x - block.topLeft.x) * CGFloat(image.width))
        }.sorted()
        if angles.count >= 3, abs(angles[angles.count / 2]) > 4 * .pi / 180 {
            let angle = angles[angles.count / 2]
            let straight = CIImage(cgImage: image).transformed(by: CGAffineTransform(rotationAngle: -angle))
            let labels = blocks.compactMap { $0.topCandidates(1).first?.string }
            let english = labels.contains { $0.matches(#"\bHouse *[:：]"#, caseInsensitive: true) }
                && labels.contains { $0.matches(#"\bSeat *[:：]"#, caseInsensitive: true) }
            if let upright = CIContext().createCGImage(straight, from: straight.extent),
               let aligned = try? observations(in: upright, languages: english ? ["en-US"] : ["zh-Hans", "en-US"]),
               !aligned.isEmpty {
                var result = lines(aligned, in: upright)
                // 转正时重采样和英文拼写纠正会改动专名。原图已认出院线和分店时，保留原字。
                if let venue = labels.first(where: {
                    $0.matches(#"(?:店[）)]?| CINEMAS?)$"#, caseInsensitive: true) && cinemaChainKeyword($0) != nil
                }), let i = result.firstIndex(where: {
                    $0.text.count == venue.count && zip($0.text, venue).filter(!=).count == 1
                }), english || cinemaChainKeyword(result[i].text) == nil {
                    result[i].text = venue
                }
                return result
            }
        }
        return lines(blocks, in: image)
    }

    private static func observations(in image: CGImage, languages: [String] = ["zh-Hans", "en-US"]) throws -> [VNRecognizedTextObservation] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = true
        // 默认只认高过图高 1/32 的字：长截图里的正文会被漏掉，改成 12 像素起
        let height = CGFloat(image.height)
        request.minimumTextHeight = Float(min(1.0 / 32, 12 / max(height, 1)))
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return request.results ?? []
    }

    private static func lines(_ blocks: [VNRecognizedTextObservation], in image: CGImage) -> [OCRLine] {
        let size = CGSize(width: image.width, height: image.height)
        let lines = blocks.compactMap { observation -> OCRLine? in
            guard let text = observation.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return nil }
            return OCRLine(text: text, box: pixelRect(observation.boundingBox, in: size))
        }
        return rows(lines).flatMap { $0 }
    }

    /// 二维码、条形码的位置（左上角为原点，像素）
    public static func barcodeBoxes(_ image: CGImage) throws -> [CGRect] {
        let request = VNDetectBarcodesRequest()
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let size = CGSize(width: image.width, height: image.height)
        return (request.results ?? []).map { pixelRect($0.boundingBox, in: size) }
    }

    /// 把二维码、条形码涂掉：发给 AI 之前用，待看场次的取票二维码拿去就能取票。没有码时原样返回
    public static func maskingBarcodes(_ image: CGImage) throws -> CGImage {
        let boxes = try barcodeBoxes(image)
        guard !boxes.isEmpty else { return image }
        let width = image.width, height = image.height
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0.15, alpha: 1))
        for box in boxes {
            // 码的边缘留一圈，免得认出来的框偏小时露出一条
            let pad = max(box.width, box.height) * 0.08
            let r = box.insetBy(dx: -pad, dy: -pad)
            context.fill(CGRect(x: r.minX, y: CGFloat(height) - r.maxY, width: r.width, height: r.height))
        }
        return context.makeImage() ?? image
    }

    /// 整页文字：同一排的块用空格连起来，排与排之间换行。给票面规则解析和 AI 提示用
    public static func fullText(_ lines: [OCRLine]) -> String {
        rows(lines).map { $0.map(\.text).joined(separator: " ") }.joined(separator: "\n")
    }

    /// 按文字中心分排。始终和本排第一个块比较，避免副券的大字把相邻几行串成一排。
    static func rows(_ lines: [OCRLine]) -> [[OCRLine]] {
        var rows: [[OCRLine]] = []
        for line in lines.sorted(by: { $0.box.midY < $1.box.midY }) {
            if let first = rows.last?.first,
               line.box.midY - first.box.midY < min(first.box.height, line.box.height) / 2 {
                rows[rows.count - 1].append(line)
            } else {
                rows.append([line])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX } }
    }

    /// Vision 的框是 0...1、左下角为原点
    private static func pixelRect(_ normalized: CGRect, in size: CGSize) -> CGRect {
        CGRect(
            x: normalized.minX * size.width,
            y: (1 - normalized.maxY) * size.height,
            width: normalized.width * size.width,
            height: normalized.height * size.height
        )
    }
}
