import Flutter
import ImageIO
import UIKit

/// 长图一段一段解码，接口和安卓端一致。在后台队列里按顺序执行，不卡界面。
final class LongImages {
  private var open: [Int: CGImage] = [:]
  private var next = 1
  private let channel: FlutterMethodChannel

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "comic/images", binaryMessenger: messenger, codec: FlutterStandardMethodCodec.sharedInstance(),
      taskQueue: messenger.makeBackgroundTaskQueue?())
    channel.setMethodCallHandler { [weak self] call, result in
      result(autoreleasepool { self?.handle(call) })
    }
  }

  private func fail(_ text: String) -> FlutterError { FlutterError(code: "images", message: text, details: nil) }

  private func handle(_ call: FlutterMethodCall) -> Any? {
    switch call.method {
    case "open":
      guard let data = (call.arguments as? FlutterStandardTypedData)?.data,
        let source = CGImageSourceCreateWithData(data as CFData, nil),
        let size = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
        let width = size[kCGImagePropertyPixelWidth] as? Int, let height = size[kCGImagePropertyPixelHeight] as? Int,
        // 留住解码结果，后面几段就不用重新解；太大时宁可慢一点
        let image = CGImageSourceCreateImageAtIndex(
          source, 0, [kCGImageSourceShouldCache: width * height <= 40_000_000] as CFDictionary)
      else { return fail("打不开图片") }
      let id = next
      next += 1
      open[id] = image
      return id
    case "read":
      guard let a = call.arguments as? [String: Int], let image = open[a["id"] ?? 0],
        let top = a["top"], let rows = a["height"], let maxWidth = a["maxWidth"]
      else { return fail("图片已关闭") }
      return read(image, top: top, rows: min(rows, image.height - top), maxWidth: maxWidth)
    case "close":
      if let id = call.arguments as? Int { open.removeValue(forKey: id) }
      return nil
    default: return FlutterMethodNotImplemented
    }
  }

  private func read(_ image: CGImage, top: Int, rows: Int, maxWidth: Int) -> Any {
    guard let part = image.cropping(to: CGRect(x: 0, y: top, width: image.width, height: rows)) else {
      return fail("裁切失败")
    }
    let scale = min(1, Double(maxWidth) / Double(image.width))
    let width = max(1, Int(Double(image.width) * scale)), height = max(1, Int((Double(rows) * scale).rounded()))
    var pixels = Data(count: width * height * 4)
    let drawn = pixels.withUnsafeMutableBytes { p -> Bool in
      guard
        let c = CGContext(
          data: p.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      c.interpolationQuality = .high
      c.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return drawn
      ? ["pixels": FlutterStandardTypedData(bytes: pixels), "width": width, "height": height] : fail("解码失败")
  }
}
