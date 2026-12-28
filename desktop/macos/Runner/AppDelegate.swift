import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private enum Quit { case idle, checking, approved }
  private var quit = Quit.idle

  // Keep a second Quit from bypassing the pending Flutter confirmation.
  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if quit == .approved { return .terminateNow }
    guard quit == .idle else { return .terminateCancel }
    guard let channel = (mainFlutterWindow as? MainFlutterWindow)?.workspaceChannel else {
      return .terminateNow
    }
    quit = .checking
    channel.invokeMethod("shouldQuit", arguments: nil) { answer in
      self.quit = answer as? Bool == true ? .approved : .idle
      if self.quit == .approved { sender.terminate(self) }
    }
    return .terminateCancel
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
