import 'dart:convert';
import 'dart:ui';

import 'package:cicadax/browser/desk_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('missing order differs from deliberately closing all windows', () {
    final layout = DeskLayout()..restore({});
    expect(layout.stack, [DeskPanel.history, DeskPanel.content]);
    layout.restore({'order': []});
    expect(layout.stack, isEmpty);
  });

  test('legacy records round trip without duplicate or removed panels', () {
    final layout = DeskLayout()
      ..restore({
        'order': ['agent', 'old', 'agent', 'content'],
        'historyTab': true,
        'historyNotebook': true,
        'frames': {
          'agent': {
            'folded': true,
            'position': [20, 30],
            'size': [420, 250],
          },
        },
      });
    final copy = DeskLayout()..restore(jsonDecode(jsonEncode(layout.toJson())));
    expect(copy.stack, [DeskPanel.agent, DeskPanel.content]);
    expect(copy.pinsOnly && copy.showHistory, isTrue);
    final frame = copy.layouts[DeskPanel.agent]!;
    expect(frame.position, const Offset(20, 30));
    expect(frame.size, const Size(420, 250));
    expect(frame.folded, isTrue);
  });

  test('toggle focuses and expands before closing', () {
    final layout = DeskLayout()..restore({});
    layout.layouts[DeskPanel.history]!.folded = true;
    layout.toggle(DeskPanel.history);
    expect(layout.stack.last, DeskPanel.history);
    expect(layout.layouts[DeskPanel.history]!.folded, isFalse);
    expect(layout.raise(DeskPanel.history), isFalse);
    layout.toggle(DeskPanel.history);
    expect(layout.stack, [DeskPanel.content]);
  });

  test('invalid geometry cannot replace viewport defaults', () {
    final layout = DeskLayout()
      ..restore({
        'frames': {
          'content': {
            'size': [0, -1],
            'position': [double.infinity, 1],
          },
        },
      });
    expect(layout.layouts[DeskPanel.content]!.position, isNull);
    expect(layout.layouts[DeskPanel.content]!.size, isNull);
  });
}
