import 'dart:async';
import 'dart:js_interop';

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../language.dart';
import '../visuals.dart';

class MermaidDiagram extends StatefulWidget {
  const MermaidDiagram({super.key, required this.source});
  final String source;
  @override
  State<MermaidDiagram> createState() => _MermaidDiagramState();
}

class _MermaidDiagramState extends State<MermaidDiagram> {
  double ratio = 2;
  bool showSource = false, failed = false;
  Timer? timeout;
  StreamSubscription<web.MessageEvent>? messages;

  void attach(Object element) {
    final frame = element as web.HTMLIFrameElement;
    frame.setAttribute('sandbox', 'allow-scripts');
    frame.setAttribute('referrerpolicy', 'no-referrer');
    frame.style
      ..border = '0'
      ..pointerEvents = 'none'
      ..width = '100%'
      ..height = '100%';
    frame.title = 'Mermaid';
    messages?.cancel();
    timeout?.cancel();
    messages = web.window.onMessage.listen((event) {
      // Different sandboxed frames share the serialized origin "null".
      if (frame.contentWindow == null ||
          event.source != frame.contentWindow ||
          event.data == null ||
          !event.data!.isA<JSNumber>()) {
        return;
      }
      final value = (event.data as JSNumber).toDartDouble;
      timeout?.cancel();
      if (mounted) {
        setState(() {
          failed = !value.isFinite || value <= 0;
          if (!failed) ratio = value;
        });
      }
    });
    timeout = Timer(const Duration(seconds: 30), () {
      if (mounted) setState(() => failed = true);
    });
    frame.src =
        "${Uri.base.resolve('diagram.html')}#${Uri.encodeComponent(widget.source)}";
  }

  @override
  void dispose() {
    timeout?.cancel();
    messages?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final invalid = failed || widget.source.length > 50000;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!invalid && !showSource)
          LayoutBuilder(
            builder: (_, box) => SizedBox(
              height: (box.maxWidth / ratio).clamp(90, 740).toDouble(),
              child: HtmlElementView.fromTagName(
                tagName: 'iframe',
                onElementCreated: attach,
              ),
            ),
          ),
        if (invalid)
          Text(tr.diagramUnavailable, style: const TextStyle(color: muted)),
        if (showSource || invalid)
          SelectableText(
            widget.source,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          ),
        if (!invalid)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () {
                timeout?.cancel();
                setState(() => showSource = !showSource);
              },
              icon: Icon(
                showSource ? Icons.schema_outlined : Icons.code,
                size: 16,
              ),
              label: Text(showSource ? tr.showDiagram : tr.diagramSource),
            ),
          ),
      ],
    );
  }
}
