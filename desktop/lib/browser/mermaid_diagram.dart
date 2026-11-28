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
    configureDiagramFrame(frame);
    messages?.cancel();
    timeout?.cancel();
    messages = web.window.onMessage.listen((event) {
      // Different sandboxed frames share the serialized origin "null".
      if (frame.contentWindow == null ||
          event.source.strictNotEquals(frame.contentWindow).toDart ||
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

  void openViewer() {
    showDialog<void>(
      context: context,
      useSafeArea: false,
      builder: (_) => _DiagramViewer(source: widget.source),
    );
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
              child: Stack(
                fit: StackFit.expand,
                children: [
                  IgnorePointer(
                    child: HtmlElementView.fromTagName(
                      tagName: 'iframe',
                      onElementCreated: attach,
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: tr.expandDiagram,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.zoomIn,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: openViewer,
                      ),
                    ),
                  ),
                ],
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
        if (!invalid && !showSource)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: openViewer,
              icon: const Icon(Icons.fullscreen, size: 17),
              label: Text(tr.expandDiagram),
            ),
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

void configureDiagramFrame(web.HTMLIFrameElement frame) {
  frame.setAttribute('sandbox', 'allow-scripts');
  frame.setAttribute('referrerpolicy', 'no-referrer');
  frame.style
    ..border = '0'
    ..pointerEvents = 'none'
    ..width = '100%'
    ..height = '100%';
  frame.title = 'Mermaid';
}

class _DiagramViewer extends StatefulWidget {
  const _DiagramViewer({required this.source});
  final String source;
  @override
  State<_DiagramViewer> createState() => _DiagramViewerState();
}

class _DiagramViewerState extends State<_DiagramViewer> {
  final camera = TransformationController();
  Size viewport = Size.zero;
  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  void zoom(double factor) {
    final old = camera.value.getMaxScaleOnAxis();
    final size = (old * factor).clamp(.25, 8.0);
    final center = viewport.center(Offset.zero);
    final anchor = camera.toScene(center);
    camera.value = Matrix4.identity()
      ..translateByDouble(
        center.dx - anchor.dx * size,
        center.dy - anchor.dy * size,
        0,
        1,
      )
      ..scaleByDouble(size, size, 1, 1);
  }

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    backgroundColor: paper,
    child: SafeArea(
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 16),
              const Expanded(child: Text('Mermaid')),
              IconButton(
                tooltip: tr.canvasZoomOut,
                onPressed: () => zoom(.8),
                icon: const Icon(Icons.zoom_out),
              ),
              ValueListenableBuilder(
                valueListenable: camera,
                builder: (_, matrix, _) =>
                    Text('${(matrix.getMaxScaleOnAxis() * 100).round()}%'),
              ),
              IconButton(
                tooltip: tr.canvasZoomIn,
                onPressed: () => zoom(1.25),
                icon: const Icon(Icons.zoom_in),
              ),
              IconButton(
                tooltip: tr.canvasFit,
                onPressed: () => camera.value = Matrix4.identity(),
                icon: const Icon(Icons.fit_screen),
              ),
              IconButton(
                tooltip: tr.close,
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) {
                viewport = box.biggest;
                return InteractiveViewer(
                  transformationController: camera,
                  minScale: .25,
                  maxScale: 8,
                  boundaryMargin: const EdgeInsets.all(double.infinity),
                  child: SizedBox.expand(
                    child: IgnorePointer(
                      child: HtmlElementView.fromTagName(
                        tagName: 'iframe',
                        onElementCreated: (element) {
                          final frame = element as web.HTMLIFrameElement;
                          configureDiagramFrame(frame);
                          frame.src =
                              "${Uri.base.resolve('diagram.html')}#${Uri.encodeComponent(widget.source)}";
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
