import Flutter
import PhotosUI
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var files: ComicFiles?
  private var images: LongImages?
  private var screen: ComicScreen?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "Comic") else { return }
    files = ComicFiles(registrar.messenger())
    images = LongImages(registrar.messenger())
    screen = ComicScreen(registrar.messenger())
  }
}

private struct Problem: LocalizedError {
  let text: String
  init(_ text: String) { self.text = text }
  var errorDescription: String? { text }
}

private struct NoSpace: Error {}

/// 看漫画时的亮度。iOS 改的是整个屏幕，所以离开阅读器或切到别的应用时要自己还原。
final class ComicScreen {
  private var wanted: CGFloat?
  private var original: CGFloat?

  init(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "comic/screen", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "brightness": result(Double(self.original ?? UIScreen.main.brightness))
      case "setBrightness":
        self.wanted = (call.arguments as? Double).map { CGFloat($0) }
        self.wanted == nil ? self.restore() : self.apply()
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
    let center = NotificationCenter.default
    center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) {
      [weak self] _ in self?.restore()
    }
    center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) {
      [weak self] _ in self?.apply()
    }
  }

  private func apply() {
    guard let wanted = wanted, UIApplication.shared.applicationState == .active else { return }
    if original == nil { original = UIScreen.main.brightness }
    UIScreen.main.brightness = wanted
  }

  private func restore() {
    if let original = original { UIScreen.main.brightness = original }
    original = nil
  }
}

/// 选文件和复制，接口和安卓端一致。选中的文件直接按路径读，不先复制。
final class ComicFiles: NSObject, UIDocumentPickerDelegate, PHPickerViewControllerDelegate {
  private let channel: FlutterMethodChannel
  private let work = DispatchQueue(label: "comic.files", qos: .userInitiated)
  private var pending: FlutterResult?
  private var saving = false

  /// 从相册选的图是复制出来的，用完删掉。
  private var copies: Set<Int> = []
  private var open: [Int: URL] = [:]
  private var next = 1
  private let lock = NSLock()
  private var cancelled = false

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "comic/files", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "pick":
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: false)
      picker.allowsMultipleSelection = call.arguments as? Bool ?? true
      show(picker, result)
    case "pickImage":
      // 系统的选图窗口，不需要相册权限
      var configuration = PHPickerConfiguration()
      configuration.filter = .images
      let picker = PHPickerViewController(configuration: configuration)
      picker.delegate = self
      present(picker, result)
    case "save":
      guard let path = args["path"] as? String else { return result(false) }
      saving = pending == nil
      // 文件名就是保存窗口里的名字
      show(UIDocumentPickerViewController(forExporting: [URL(fileURLWithPath: path)], asCopy: true), result)
    case "comicsDir": reply(result) { try Self.comicsDir().path }
    case "copy":
      setCancelled(false)
      guard let id = args["fd"] as? Int, let url = open[id], let target = args["target"] as? String else {
        return result(FlutterError(code: "files", message: "文件已关闭", details: nil))
      }
      work.async { self.reply(result) { try self.copy(url, to: URL(fileURLWithPath: target)) } }
    case "cancelCopy":
      setCancelled(true)
      result(nil)
    case "release":
      if let id = args["fd"] as? Int, let url = open.removeValue(forKey: id) {
        let copied = copies.remove(id) != nil
        work.async {
          copied ? try? FileManager.default.removeItem(at: url) : url.stopAccessingSecurityScopedResource()
        }
      }
      result(nil)
    case "titleOrder": result(titleOrder(call.arguments as? [String] ?? []))
    case "device": result(device())
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func reply(_ result: @escaping FlutterResult, _ body: () throws -> Any?) {
    let value: Any?
    do {
      value = try body()
    } catch {
      let ns = error as NSError
      let full = error is NoSpace || (ns.domain == NSPOSIXErrorDomain && ns.code == Int(ENOSPC))
        || (ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteOutOfSpaceError)
      value = FlutterError(code: full ? "space" : "files", message: "\(error)", details: nil)
    }
    if Thread.isMainThread { result(value) } else { DispatchQueue.main.async { result(value) } }
  }

  // MARK: 选文件

  private func show(_ picker: UIDocumentPickerViewController, _ result: @escaping FlutterResult) {
    picker.delegate = self
    present(picker, result)
  }

  private func present(_ picker: UIViewController, _ result: @escaping FlutterResult) {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    guard pending == nil, var top = scene?.keyWindow?.rootViewController else {
      return result(FlutterError(code: "files", message: "现在不能选择文件", details: nil))
    }
    while let presented = top.presentedViewController { top = presented }
    pending = result
    // 选图窗口下滑关掉时没有通知，所以不让下滑，只能点取消
    if picker is PHPickerViewController { picker.isModalInPresentation = true }
    top.present(picker, animated: true)
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard let result = pending else { return }
    pending = nil
    guard let item = results.first?.itemProvider else { return result(nil) }
    let name = item.suggestedName ?? "图片"
    item.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, _ in
      // 离开这里系统就会删掉原来的，所以先搬走
      let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      let ok = url.map { (try? FileManager.default.moveItem(at: $0, to: copy)) != nil } ?? false
      let size = (try? copy.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
      DispatchQueue.main.async {
        guard ok else { return result([["name": name]]) }
        let id = self.next
        self.next += 1
        self.open[id] = copy
        self.copies.insert(id)
        result([["fd": id, "size": size, "name": name, "path": copy.path]])
      }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let result = pending
    pending = nil
    result?(saving ? false : nil)
    saving = false
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let result = pending else { return }
    pending = nil
    if saving {
      saving = false
      return result(true)
    }
    urls.forEach { _ = $0.startAccessingSecurityScopedResource() }
    work.async {
      let sizes = urls.map { url -> Int? in
        // 文件还在 iCloud 上时，这里会先等它下载完
        var size: Int?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: nil) {
          size = (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        }
        return size
      }
      DispatchQueue.main.async {
        result(zip(urls, sizes).map { url, size -> [String: Any] in
          // 读不了的只报名字，不影响同一批的其他文件
          guard let size = size else {
            url.stopAccessingSecurityScopedResource()
            return ["name": url.lastPathComponent]
          }
          let id = self.next
          self.next += 1
          self.open[id] = url
          return ["fd": id, "size": size, "name": url.lastPathComponent, "path": url.path]
        })
      }
    }
  }

  // MARK: 复制

  /// 漫画不进 iCloud 备份，否则会占满用户的云空间。
  private static func comicsDir() throws -> URL {
    var dir = try FileManager.default
      .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
      .appendingPathComponent("comics", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try dir.setResourceValues(values)
    return dir
  }

  private func setCancelled(_ value: Bool) {
    lock.lock()
    cancelled = value
    lock.unlock()
  }

  private var isCancelled: Bool {
    lock.lock()
    defer { lock.unlock() }
    return cancelled
  }

  private func copy(_ url: URL, to target: URL) throws -> Any? {
    // 同一个磁盘上可以瞬间克隆，而且不多占空间；不行再逐段复制
    if clonefile(url.path, target.path, 0) == 0 { return nil }
    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    let free = try target.deletingLastPathComponent()
      .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    if let free = free, free < Int64(size) + (200 << 20) { throw NoSpace() }
    do {
      let from = try FileHandle(forReadingFrom: url)
      defer { try? from.close() }
      guard FileManager.default.createFile(atPath: target.path, contents: nil) else { throw Problem("写不进去") }
      let to = try FileHandle(forWritingTo: target)
      defer { try? to.close() }
      var done = 0
      var told = Date.distantPast
      while done < size {
        if isCancelled { throw Problem("已取消") }
        let count = try autoreleasepool { () -> Int in
          guard let part = try from.read(upToCount: 4 << 20), !part.isEmpty else { throw Problem("复制中断") }
          try to.write(contentsOf: part)
          return part.count
        }
        done += count
        if Date().timeIntervalSince(told) >= 0.1 {
          told = Date()
          let value = Double(done) / Double(size)
          DispatchQueue.main.async { self.channel.invokeMethod("progress", arguments: value) }
        }
      }
      try to.synchronize()
    } catch {
      try? FileManager.default.removeItem(at: target)
      throw error
    }
    return nil
  }

  private func titleOrder(_ titles: [String]) -> [Int] {
    let locale = Locale(identifier: "zh@collation=pinyin")
    return titles.indices.sorted {
      titles[$0].compare(titles[$1], options: [.numeric, .caseInsensitive], range: nil, locale: locale)
        == .orderedAscending
    }
  }

  private func device() -> [String: Any] {
    let free = (try? Self.comicsDir().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
      .volumeAvailableCapacityForImportantUsage
    let rate = Double(UIScreen.main.maximumFramesPerSecond)
    return [
      "model": UIDevice.current.model,
      "system": "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
      "refreshRate": rate,
      "maxRefreshRate": rate,
      "freeBytes": free ?? 0,
      "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
    ]
  }
}
