import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/services.dart' show rootBundle;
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
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!invalid && !showSource)
              ColoredBox(
                color: diagramSurface,
                child: LayoutBuilder(
                  builder: (_, box) => SizedBox(
                    height: (box.maxWidth / ratio).clamp(90, 740).toDouble(),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _DiagramFrame(
                          source: widget.source,
                          onResult: (value) => setState(() {
                            failed = value == null;
                            if (value != null) ratio = value;
                          }),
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
              )
            else
              _DiagramSource(source: widget.source, failed: invalid),
            if (!invalid)
              DecoratedBox(
                decoration: const BoxDecoration(
                  color: frost,
                  border: Border(top: BorderSide(color: line)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 4,
                    children: [
                      TextButton.icon(
                        onPressed: () =>
                            setState(() => showSource = !showSource),
                        icon: Icon(
                          showSource ? Icons.schema_outlined : Icons.code,
                          size: 16,
                        ),
                        label: Text(
                          showSource ? tr.showDiagram : tr.diagramSource,
                        ),
                      ),
                      if (!showSource)
                        TextButton.icon(
                          onPressed: openViewer,
                          icon: const Icon(Icons.fullscreen, size: 17),
                          label: Text(tr.expandDiagram),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DiagramSource extends StatelessWidget {
  const _DiagramSource({required this.source, required this.failed});
  final String source;
  final bool failed;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: frost,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (failed) ...[
            DeskNotice(tr.diagramUnavailable, tone: NoticeTone.error),
            const SizedBox(height: 12),
          ],
          SelectableText(
            source,
            style: const TextStyle(
              color: ink,
              fontFamily: 'monospace',
              fontSize: 13,
              height: 1.55,
            ),
          ),
        ],
      ),
    ),
  );
}

class _DiagramFrame extends StatefulWidget {
  const _DiagramFrame({
    super.key,
    required this.source,
    required this.onResult,
  });
  final String source;
  final ValueChanged<double?> onResult;
  @override
  State<_DiagramFrame> createState() => _DiagramFrameState();
}

class _DiagramFrameState extends State<_DiagramFrame> {
  // The sandbox has an opaque origin. Share the public bundled font without
  // granting it access to the page, the local data bridge or any font server.
  static final typeface = rootBundle
      .load('assets/fonts/MiSans-Regular.ttf')
      .then(
        (bytes) => web.Blob(
          <web.BlobPart>[
            bytes.buffer
                .asUint8List(bytes.offsetInBytes, bytes.lengthInBytes)
                .toJS,
          ].toJS,
        ),
      );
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
    messages = web.window.onMessage.listen((event) async {
      // Different sandboxed frames share the serialized origin "null".
      final target = frame.contentWindow, data = event.data;
      if (target == null ||
          event.source.strictNotEquals(target).toDart ||
          data == null) {
        return;
      }
      if (data.isA<JSString>() && (data as JSString).toDart == 'diagram-font') {
        JSAny reply;
        try {
          reply = await typeface;
        } catch (_) {
          reply = 'font-unavailable'.toJS;
        }
        if (mounted) target.postMessage(reply, '*'.toJS);
        return;
      }
      if (!data.isA<JSNumber>()) return;
      final value = (data as JSNumber).toDartDouble;
      timeout?.cancel();
      if (mounted) {
        widget.onResult(value.isFinite && value > 0 ? value : null);
      }
    });
    timeout = Timer(const Duration(seconds: 30), () {
      if (mounted) widget.onResult(null);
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
  Widget build(BuildContext context) => IgnorePointer(
    child: HtmlElementView.fromTagName(
      tagName: 'iframe',
      onElementCreated: attach,
    ),
  );
}

class _DiagramViewer extends StatefulWidget {
  const _DiagramViewer({required this.source});
  final String source;
  @override
  State<_DiagramViewer> createState() => _DiagramViewerState();
}

class _DiagramViewerState extends State<_DiagramViewer> {
  final camera = TransformationController();
  final frameKey = GlobalKey<_DiagramFrameState>();
  int viewRevision = 0;
  Size viewport = Size.zero;
  bool failed = false;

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

  void fitDiagram() {
    // InteractiveViewer owns the fling. Keep the rendered frame while replacing
    // the gesture state, then fit after its animation has been disposed.
    setState(() => viewRevision++);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) camera.value = Matrix4.identity();
    });
  }

  Widget zoomTools() => DecoratedBox(
    decoration: BoxDecoration(
      color: frost,
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      children: [
        IconButton(
          tooltip: tr.canvasZoomOut,
          onPressed: () => zoom(.8),
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 44,
          child: ValueListenableBuilder(
            valueListenable: camera,
            builder: (_, matrix, _) => Text(
              '${(matrix.getMaxScaleOnAxis() * 100).round()}%',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: muted,
                fontSize: 12,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: tr.canvasZoomIn,
          onPressed: () => zoom(1.25),
          icon: const Icon(Icons.add),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    backgroundColor: diagramSurface,
    child: SafeArea(
      child: Column(
        children: [
          Material(
            color: paper,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              child: IconTheme(
                data: const IconThemeData(color: ink, size: 19),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Mermaid',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (!failed) ...[
                      zoomTools(),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: tr.fitDiagram,
                        onPressed: fitDiagram,
                        icon: const Icon(Icons.fit_screen),
                      ),
                      const SizedBox(width: 4),
                    ],
                    IconButton(
                      tooltip: tr.close,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1, color: line),
          Expanded(
            child: failed
                ? SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: _DiagramSource(source: widget.source, failed: true),
                  )
                : LayoutBuilder(
                    builder: (_, box) {
                      viewport = box.biggest;
                      return InteractiveViewer(
                        key: ValueKey(viewRevision),
                        transformationController: camera,
                        minScale: .25,
                        maxScale: 8,
                        boundaryMargin: const EdgeInsets.all(double.infinity),
                        child: SizedBox.expand(
                          child: _DiagramFrame(
                            key: frameKey,
                            source: widget.source,
                            onResult: (value) {
                              if (value == null) setState(() => failed = true);
                            },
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
