import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'language.dart';
import 'visuals.dart';

// Expose read-only content as text in the Web accessibility tree.
Widget deskCopyableText(String text, {required TextStyle style}) =>
    SelectionArea(child: Text(text, style: style));

MaterialPageRoute<void> deskRoute({required WidgetBuilder builder}) =>
    MaterialPageRoute<void>(
      builder: (context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.maybePop(context),
        },
        child: Focus(autofocus: true, child: builder(context)),
      ),
    );

class DeskField extends StatelessWidget {
  const DeskField(
    this.title, {
    super.key,
    required this.child,
    this.help,
    this.error,
  });
  final String title;
  final Widget child;
  final String? help, error;
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: context.desk.label),
        const SizedBox(height: 8),
        Semantics(label: title, child: child),
        if (error != null || help != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Semantics(
              liveRegion: error != null,
              child: Text(
                error ?? help!,
                style: error != null
                    ? context.desk.help.copyWith(color: context.desk.errorInk)
                    : context.desk.help,
              ),
            ),
          ),
      ],
    );
  }
}

class DeskSelect<T extends Object> extends StatefulWidget {
  const DeskSelect({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.hint,
    this.width,
    this.label,
  });
  final T? value;
  final Map<T, String> options;
  final ValueChanged<T>? onChanged;
  final String? hint, label;
  final double? width;
  @override
  State<DeskSelect<T>> createState() => _DeskSelectState<T>();
}

class _DeskSelectState<T extends Object> extends State<DeskSelect<T>> {
  final anchorFocus = FocusNode();
  final current = FocusNode();

  @override
  void dispose() {
    anchorFocus.dispose();
    current.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.desk;
    final active = widget.onChanged != null && widget.options.isNotEmpty;
    final text = widget.options[widget.value];
    final highlighted = text == null
        ? widget.options.keys.firstOrNull
        : widget.value;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.constrainWidth(
          widget.width ?? (box.hasBoundedWidth ? box.maxWidth : 180),
        );
        final menuWidth = math.min(
          math.max(
            width,
            widget.options.values.any((v) => v.length > 12) ? 224.0 : 152.0,
          ),
          math.max(1.0, MediaQuery.sizeOf(context).width - 24),
        );
        return MenuAnchor(
          childFocusNode: anchorFocus,
          alignmentOffset: const Offset(0, 4),
          style: MenuStyle(
            minimumSize: WidgetStatePropertyAll(Size(menuWidth, 0)),
            maximumSize: WidgetStatePropertyAll(Size(menuWidth, 328)),
          ),
          onOpen: () {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || current.context == null) return;
              current.requestFocus();
              Scrollable.ensureVisible(current.context!, alignment: 0.5);
            });
          },
          menuChildren: [
            for (final item in widget.options.entries)
              Semantics(
                selected: item.key == widget.value,
                child: MenuItemButton(
                  focusNode: item.key == highlighted ? current : null,
                  onPressed: active
                      ? () => widget.onChanged?.call(item.key)
                      : null,
                  child: SizedBox(
                    width: math.max(1, menuWidth - 26),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.value,
                            style: c.value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (item.key == widget.value)
                          Icon(Icons.check, size: 16, color: c.actionColor),
                      ],
                    ),
                  ),
                ),
              ),
          ],
          builder: (context, menu, _) {
            void open() {
              if (active && !menu.isOpen) menu.open();
            }

            return CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.arrowDown): open,
                const SingleActivator(LogicalKeyboardKey.arrowUp): open,
              },
              child: Semantics(
                label: widget.label,
                expanded: menu.isOpen,
                child: SizedBox(
                  width: width,
                  child: OutlinedButton(
                    focusNode: anchorFocus,
                    onPressed: active
                        ? () => menu.isOpen ? menu.close() : open()
                        : null,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.only(
                        left: 12,
                        right: 8,
                        top: 6,
                        bottom: 6,
                      ),
                      backgroundColor: c.paper,
                      disabledBackgroundColor: c.disabledBg,
                      side: menu.isOpen
                          ? BorderSide(color: c.focus, width: 2)
                          : null,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            text ?? widget.hint ?? '—',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: active && text != null ? c.value : c.help,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          menu.isOpen
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          size: 16,
                          color: c.muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class DeskTabs<T extends Object> extends StatefulWidget {
  const DeskTabs({
    super.key,
    this.showCheck = false,
    required this.value,
    required this.labels,
    required this.onChanged,
  });
  final T value;
  final Map<T, String> labels;
  final bool showCheck;
  final ValueChanged<T>? onChanged;
  @override
  State<DeskTabs<T>> createState() => _DeskTabsState<T>();
}

class _DeskTabsState<T extends Object> extends State<DeskTabs<T>> {
  final tabs = <T, FocusNode>{};

  @override
  void dispose() {
    for (final node in tabs.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.desk;
    final DeskTabs(:labels, :value, :onChanged) = widget;
    void step(int direction) {
      if (onChanged == null || labels.isEmpty) return;
      final options = labels.keys.toList();
      final next =
          options[(options.indexOf(value) + direction) % options.length];
      tabs[next]?.requestFocus();
      onChanged(next);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => step(1),
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.frost,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: LayoutBuilder(
            builder: (context, box) {
              final narrow =
                  labels.length > 2 &&
                  box.maxWidth / labels.length <
                      MediaQuery.textScalerOf(context).scale(80);
              final columns = narrow ? 2 : labels.length;
              return Wrap(
                children: [
                  for (final entry in labels.entries)
                    SizedBox(
                      width: box.maxWidth / columns,
                      child: Semantics(
                        selected: value == entry.key,
                        child: TextButton(
                          focusNode: tabs.putIfAbsent(entry.key, FocusNode.new)
                            ..skipTraversal = value != entry.key,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 26),
                            backgroundColor: value == entry.key
                                ? c.tab
                                : Colors.transparent,
                            padding: const EdgeInsets.symmetric(
                              vertical: 3,
                              horizontal: 4,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                          onPressed: onChanged == null
                              ? null
                              : () => onChanged(entry.key),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (widget.showCheck && value == entry.key) ...[
                                Icon(
                                  Icons.check,
                                  size: 14,
                                  color: c.actionColor,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Flexible(
                                child: Text(
                                  entry.value,
                                  maxLines: labels.length > 2 ? null : 1,
                                  overflow: labels.length > 2
                                      ? TextOverflow.visible
                                      : TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: c.label.copyWith(
                                    color: onChanged == null
                                        ? c.muted
                                        : value == entry.key
                                        ? c.ink
                                        : c.secondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class DeskDialog extends StatelessWidget {
  const DeskDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.width = 420,
  });
  final Widget title;
  final Widget? content;
  final List<Widget> actions;
  final double width;
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: size.width * .03,
        vertical: 16,
      ),
      constraints: BoxConstraints(maxWidth: width),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: DefaultTextStyle(
                    style: context.desk.sectionTitle,
                    child: Semantics(
                      container: true,
                      header: true,
                      child: title,
                    ),
                  ),
                ),
                deskIconButton(
                  tooltip: tr.close,
                  onPressed: () => Navigator.maybePop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (content != null)
              Flexible(child: SingleChildScrollView(child: content)),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: actions,
            ),
          ],
        ),
      ),
    );
  }
}
