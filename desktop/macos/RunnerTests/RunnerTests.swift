import Cocoa
import Carbon.HIToolbox
import Testing
@testable import CicadaX

struct RunnerTests {
  @Test func shiftReturnPreservesLineBreaks() throws {
    let right = NSEvent.ModifierFlags(rawValue: UInt(NX_SHIFTMASK | NX_DEVICERSHIFTKEYMASK))
    for code in [kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab] {
      for flags: NSEvent.ModifierFlags in [[], .shift, right] {
        let event = try #require(NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 1,
          windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
          isARepeat: false, keyCode: UInt16(code)))
        let mapped = event.flutterReturnEvent
        if flags == .shift && code != kVK_Tab {
          #expect(mapped.modifierFlags.rawValue == UInt(NX_SHIFTMASK | NX_DEVICELSHIFTKEYMASK))
        } else {
          #expect(mapped === event)
        }
      }
    }
  }
}
