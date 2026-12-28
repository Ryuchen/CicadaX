import Cocoa
import Carbon.HIToolbox
import Security
import FlutterMacOS
#if canImport(FoundationModels)
import FoundationModels
#endif

extension NSEvent {
  // Flutter checks the side bits even when the event has only the generic Shift flag.
  var flutterReturnEvent: NSEvent {
    guard type == .keyDown || type == .keyUp,
          keyCode == kVK_Return || keyCode == kVK_ANSI_KeypadEnter,
          modifierFlags.contains(.shift),
          modifierFlags.rawValue & UInt(NX_DEVICELSHIFTKEYMASK | NX_DEVICERSHIFTKEYMASK) == 0,
          let key = cgEvent?.copy() else { return self }
    key.flags.insert(CGEventFlags(rawValue: UInt64(NX_DEVICELSHIFTKEYMASK)))
    return NSEvent(cgEvent: key) ?? self
  }
}

class MainFlutterWindow: NSWindow, NSMenuDelegate, NSWindowDelegate {
  // Request a cancellable app exit while the only window can still show the draft dialog.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.terminate(sender)
    return false
  }

  override func sendEvent(_ event: NSEvent) {
    // After Quit ends field editing, AppKit may leave the window itself as first responder.
    if event.type == .keyDown, event.keyCode != kVK_Tab, firstResponder === self, attachedSheet == nil {
      selectNextKeyView(nil)
    }
    super.sendEvent(event.flutterReturnEvent)
  }

  private(set) var workspaceChannel: FlutterMethodChannel?
  private let vault = VaultAccess()
  @IBAction func openSettings(_ sender: Any?) {
    workspaceChannel?.invokeMethod("openSettings", arguments: nil)
  }

  // AppKit's field editor mirrors Flutter's text. Editing the mirror loses changes.
  private var flutterEditor: NSTextView? {
    guard attachedSheet == nil, NSApp.keyWindow == nil || NSApp.keyWindow === self,
          let editor = firstResponder as? NSTextView, editor.window === self else { return nil }
    return editor
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    let editor = flutterEditor
    for item in menu.items {
      guard let action = item.action else { continue }
      let name = item.representedObject as? String ?? NSStringFromSelector(action)
      let route: Bool
      switch name {
      case "copy:", "cut:", "delete:": route = (editor?.selectedRange().length ?? 0) > 0
      case "selectAll:", "paste:", "pasteAsPlainText:", "undo:", "redo:": route = editor != nil
      default: continue
      }
      item.representedObject = name
      item.action = route ? #selector(editInFlutter(_:)) : NSSelectorFromString(name)
      item.target = route ? self : nil
    }
  }

  @objc private func editInFlutter(_ item: NSMenuItem) {
    guard flutterEditor != nil, let name = item.representedObject as? String else { return }
    workspaceChannel?.invokeMethod("edit", arguments: name)
  }

  override func awakeFromNib() {
    let controller = FlutterViewController()
    contentViewController = controller
    minSize = NSSize(width: 690, height: 530)
    let screenSize = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1300, height: 840)
    setContentSize(NSSize(width: min(1340, screenSize.width - 32), height: min(840, screenSize.height - 70)))
    title = "CicadaX"
    center()
    RegisterGeneratedPlugins(registry: controller)
    let channel = FlutterMethodChannel(name: "cicadax/workspace", binaryMessenger: controller.engine.binaryMessenger)
    workspaceChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      switch call.method {
      case "appearance":
        let defaults = UserDefaults.standard
        if let mode = call.arguments as? String, ["light", "dark", "system"].contains(mode) {
          defaults.set(mode, forKey: "deskAppearance")
        }
        let mode = defaults.string(forKey: "deskAppearance") ?? "system"
        switch mode {
        case "light": self.appearance = NSAppearance(named: .aqua)
        case "dark": self.appearance = NSAppearance(named: .darkAqua)
        default: self.appearance = nil
        }
        result(mode)
      case "modelProfile", "keyForModelBase", "saveModelProfile", "forgetModelProfile":
        ModelSettings.handle(call, result)
      case "storage":
        do {
          let url = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
          result(url.appendingPathComponent("CicadaX", isDirectory: true).path)
        } catch {
          result(FlutterError(code: "storage", message: "Could not open local storage.", details: nil))
        }
      case "vaultPath":
        result(self.vault.restore()?.path)
      case "chooseVault":
        self.chooseVault(call.arguments as? [String: String] ?? [:], result: result)
      case "openObsidian":
        result(self.vault.openObsidian(call.arguments as? String))
      case "openSource":
        guard let raw = call.arguments as? String,
              let parts = URLComponents(string: raw),
              parts.scheme == "https", parts.user == nil, parts.password == nil,
              parts.port == nil, let url = parts.url else {
          result(false)
          return
        }
        let allowedPaper = parts.host == "arxiv.org" &&
          parts.path.range(of: #"^/(abs|html|pdf)/[0-9]{4}\.[0-9]{4,5}v[0-9]+$"#, options: .regularExpression) != nil
        let allowedReport = parts.host == "github.com" &&
          parts.path.range(of: #"^/Ryuchen/CicadaX/wiki/AgentHarm-Weekly(-[0-9]{4}-W[0-9]{2})?$"#, options: .regularExpression) != nil
        let repoDocument = parts.host == "github.com" &&
          parts.path.hasPrefix("/Ryuchen/CicadaX/blob/main/") && parts.path.hasSuffix(".md") &&
          !parts.path.components(separatedBy: "/").contains("..")
        let xSearch = parts.host == "x.com" && parts.path == "/search" &&
          parts.fragment == nil && parts.queryItems?.count == 2 &&
          parts.queryItems?.contains(where: { $0.name == "f" && $0.value == "live" }) == true &&
          parts.queryItems?.contains(where: { $0.name == "q" && !($0.value ?? "").isEmpty && ($0.value?.count ?? 0) <= 512 }) == true
        let xPost = parts.host == "x.com" && parts.fragment == nil &&
          parts.path.range(of: #"^/i/web/status/[0-9]{1,20}$"#, options: .regularExpression) != nil
        let allowed = xSearch || (parts.query == nil && (allowedPaper || allowedReport || repoDocument || xPost))
        result(allowed && NSWorkspace.shared.open(url))
      case "tutorAvailable":
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
          let model = SystemLanguageModel.default
          result(model.isAvailable && model.supportsLocale(Locale(identifier: call.arguments as? String ?? "zh")))
        } else { result(false) }
        #else
        result(false)
        #endif
      case "askTutor":
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *),
           SystemLanguageModel.default.availability == .available,
           let args = call.arguments as? [String: String],
           let instruction = args["instruction"],
           let sources = args["sources"], let question = args["question"] {
          Task { @MainActor in
            do {
              let session = LanguageModelSession(instructions: instruction)
              let prompt = [
                args["history"] ?? "",
                "Source passages:\n\(sources.prefix(5000))",
                "Current question (answer this only):\n\(question)"
              ].filter { !$0.isEmpty }.joined(separator: "\n\n")
              let reply = try await session.respond(to: prompt)
              result(reply.content)
            } catch { result(nil) }
          }
        } else { result(nil) }
        #else
        result(nil)
        #endif
      case "research":
        let url = URL(string: "https://github.com/Ryuchen/CicadaX/wiki/AgentHarm-Weekly")!
        result(NSWorkspace.shared.open(url))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    super.awakeFromNib()
    delegate = self
  }

  private func chooseVault(_ labels: [String: String], result: @escaping FlutterResult) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = true
    panel.prompt = labels["prompt"] ?? "Select Vault"
    panel.message = labels["message"] ?? "Select the CicadaX Obsidian vault."
    let home = FileManager.default.homeDirectory(forUser: NSUserName())
      ?? FileManager.default.homeDirectoryForCurrentUser
    let documents = home.appendingPathComponent("Documents", isDirectory: true)
    let suggested = documents.appendingPathComponent("禅知 CicadaX", isDirectory: true)
    panel.directoryURL = vault.restore()
      ?? (FileManager.default.fileExists(atPath: suggested.path) ? suggested : documents)
    panel.beginSheetModal(for: self) { response in
      guard response == .OK, let selected = panel.url else {
        result(nil)
        return
      }
      do {
        result(try self.vault.connect(selected).path)
      } catch {
        result(FlutterError(code: "vault-access", message: "Could not authorize the vault folder.", details: nil))
      }
    }
  }
}

private final class VaultAccess {
  private let bookmarkKey = "CicadaXObsidianVaultBookmark"
  private var active: URL?

  deinit {
    active?.stopAccessingSecurityScopedResource()
  }

  /// Keep the scope live for Dart's file reads and writes until the window closes.
  func restore() -> URL? {
    if let active { return active }
    guard let bookmark = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
    do {
      var stale = false
      let folder = try URL(
        resolvingBookmarkData: bookmark,
        options: [.withSecurityScope, .withoutUI],
        relativeTo: nil,
        bookmarkDataIsStale: &stale
      )
      guard folder.startAccessingSecurityScopedResource() else { return nil }
      var isDirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory),
            isDirectory.boolValue else {
        folder.stopAccessingSecurityScopedResource()
        return nil
      }
      if stale {
        do {
          try saveBookmark(for: folder)
        } catch {
          folder.stopAccessingSecurityScopedResource()
          return nil
        }
      }
      active = folder
      return folder
    } catch {
      return nil
    }
  }

  func connect(_ folder: URL) throws -> URL {
    // The open panel grants access long enough to make an app-scoped bookmark.
    let previous = UserDefaults.standard.data(forKey: bookmarkKey)
    try saveBookmark(for: folder)
    active?.stopAccessingSecurityScopedResource()
    active = nil
    if let restored = restore() { return restored }

    UserDefaults.standard.set(previous, forKey: bookmarkKey)
    _ = restore()
    throw CocoaError(.fileReadNoPermission)
  }

  private func saveBookmark(for folder: URL) throws {
    let bookmark = try folder.bookmarkData(
      options: .withSecurityScope,
      includingResourceValuesForKeys: nil,
      relativeTo: nil
    )
    UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
  }

  func openObsidian(_ raw: String?) -> Bool {
    guard let root = restore() else { return false }
    let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
    var path = rootPath
    if let raw {
      guard let uri = URLComponents(string: raw),
            uri.scheme == "obsidian", uri.host == "open",
            uri.path.isEmpty, uri.user == nil, uri.password == nil, uri.port == nil,
            uri.fragment == nil, let items = uri.queryItems, items.count == 1,
            items[0].name == "path", let candidate = items[0].value,
            candidate.hasPrefix("/") else { return false }
      path = URL(fileURLWithPath: candidate).resolvingSymlinksInPath().standardizedFileURL.path
      guard path == rootPath || path.hasPrefix(rootPath + "/") else { return false }
    }
    var target = URLComponents()
    target.scheme = "obsidian"
    target.host = "open"
    let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    guard let encoded = path.addingPercentEncoding(withAllowedCharacters: unreserved) else { return false }
    target.percentEncodedQuery = "path=\(encoded)"
    guard let url = target.url else { return false }
    return NSWorkspace.shared.open(url)
  }

}

private struct ProviderProfile: Codable {
  let base: String
  let model: String
  let key: String

  var metadata: [String: Any] {
    ["base": base, "model": model, "hasKey": !key.isEmpty]
  }
}

private enum TutorProvider: String, Codable {
  case openAI, deepSeek, ollama, custom

  init(legacyBase: String) {
    switch legacyBase {
    case "", "https://api.openai.com/v1": self = .openAI
    case "https://api.deepseek.com": self = .deepSeek
    case "http://127.0.0.1:11434/v1": self = .ollama
    default: self = .custom
    }
  }
}

private struct ModelSettings: Codable {
  var enabled = false
  var activeProvider = TutorProvider.openAI
  var profiles: [String: ProviderProfile] = [:]

  private enum CodingKeys: String, CodingKey { case enabled, activeProvider, profiles }

  init() {}

  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    enabled = try values.decode(Bool.self, forKey: .enabled)
    if values.contains(.profiles) {
      activeProvider = try values.decode(TutorProvider.self, forKey: .activeProvider)
      profiles = try values.decode([String: ProviderProfile].self, forKey: .profiles)
    } else {
      // Existing installations have one flat profile in this same Keychain item.
      let legacy = try ProviderProfile(from: decoder)
      activeProvider = TutorProvider(legacyBase: legacy.base)
      if !legacy.base.isEmpty { profiles[activeProvider.rawValue] = legacy }
    }
  }

  var metadata: [String: Any] {
    ["enabled": enabled, "provider": activeProvider.rawValue,
     "profiles": profiles.mapValues { $0.metadata }]
  }

  static var query: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: "io.github.ryuchen.cicadax.tutor",
     kSecAttrAccount as String: "model-api"]
  }

  static func read() throws -> ModelSettings {
    var q = query
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &item)
    if status == errSecItemNotFound { return ModelSettings() }
    guard status == errSecSuccess, let data = item as? Data else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
    return try JSONDecoder().decode(ModelSettings.self, from: data)
  }

  func store() throws {
    let data = try JSONEncoder().encode(self)
    let attributes = [kSecValueData as String: data]
    var status = SecItemUpdate(Self.query as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      var item = Self.query
      item[kSecValueData as String] = data
      item[kSecAttrLabel as String] = "CicadaX Tutor API"
      status = SecItemAdd(item as CFDictionary, nil)
    }
    guard status == errSecSuccess else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
  }

  static func handle(_ call: FlutterMethodCall, _ result: FlutterResult) {
    do {
      var settings = try read()
      if call.method == "modelProfile" {
        result(settings.metadata)
        return
      }
      guard let args = call.arguments as? [String: Any],
            let id = args["provider"] as? String,
            let provider = TutorProvider(rawValue: id) else {
        result(FlutterError(code: "arguments", message: nil, details: nil))
        return
      }
      let previous = settings.profiles[id]
      switch call.method {
      case "keyForModelBase":
        guard let previous = previous, let base = args["base"] as? String,
              base == previous.base else { result(nil); return }
        result(previous.key)
      case "saveModelProfile":
        guard let enabled = args["enabled"] as? Bool else {
          result(FlutterError(code: "arguments", message: nil, details: nil))
          return
        }
        if enabled {
          guard let base = args["base"] as? String, !base.isEmpty,
                let model = args["model"] as? String, !model.isEmpty else {
            result(FlutterError(code: "arguments", message: nil, details: nil))
            return
          }
          let savedKey = previous?.base == base ? previous?.key : nil
          let key = (args["key"] as? String) ?? savedKey ?? ""
          settings.profiles[id] = ProviderProfile(base: base, model: model, key: key)
          settings.activeProvider = provider
        }
        settings.enabled = enabled
        try settings.store()
        result(settings.metadata)
      case "forgetModelProfile":
        settings.profiles.removeValue(forKey: id)
        if settings.activeProvider == provider { settings.enabled = false }
        try settings.store()
        result(settings.metadata)
      default: result(FlutterMethodNotImplemented)
      }
    } catch {
      result(FlutterError(code: "keychain", message: "Keychain access failed.", details: nil))
    }
  }
}
