import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'language.dart';
import 'visuals.dart';

class DeskSidebar extends StatelessWidget {
  const DeskSidebar({
    super.key,
    required this.compact,
    required this.onToggle,
    required this.children,
    required this.onSettings,
    this.settingsOpen = false,
    this.footer,
    this.onHome,
  });
  final bool compact, settingsOpen;
  final VoidCallback onToggle;
  final VoidCallback? onSettings, onHome;
  final List<Widget> children;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final c = context.desk;
    final toggle = deskIconButton(
      onPressed: onToggle,
      tooltip: compact ? tr.expandSidebar : tr.collapseSidebar,
      icon: const Icon(Icons.view_sidebar_outlined, size: 17),
    );
    final badge = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          'assets/brand/cicada-badge.png',
          width: 24,
          height: 24,
          excludeFromSemantics: true,
        ),
        const SizedBox(width: 8),
        Text('CicadaX', style: c.sectionTitle),
      ],
    );
    final sidebar = Material(
      color: c.sidebar,
      child: Container(
        width: compact ? 56 : 208,
        padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 12),
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: c.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 60,
              child: Row(
                mainAxisAlignment: compact
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.spaceBetween,
                children: [
                  if (!compact)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: onHome == null
                          ? badge
                          : Semantics(
                              button: true,
                              label: tr.personalDesk,
                              child: InkWell(
                                onTap: onHome,
                                hoverColor: Colors.transparent,
                                child: badge,
                              ),
                            ),
                    ),
                  toggle,
                ],
              ),
            ),
            Expanded(
              child: ListView(padding: EdgeInsets.zero, children: children),
            ),
            ?footer,
            Divider(height: 16, color: c.line),
            if (compact) ...[
              DeskLink(
                icon: Icons.settings_outlined,
                label: tr.settings,
                active: settingsOpen,
                onTap: onSettings,
              ),
              const AppearanceSwitch(compact: true),
            ] else
              Row(
                children: [
                  Expanded(
                    child: DeskLink(
                      icon: Icons.settings_outlined,
                      label: tr.settings,
                      active: settingsOpen,
                      onTap: onSettings,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const AppearanceSwitch(),
                ],
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    // Keep same-height navigation links out of the reader's Tab sequence.
    return FocusTraversalGroup(child: sidebar);
  }
}

class DeskGroup extends StatelessWidget {
  const DeskGroup(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) => box.maxWidth < 80
        ? const Divider(height: 20)
        : Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
            child: Text(title, style: context.desk.help),
          ),
  );
}

class DeskLink extends StatelessWidget {
  const DeskLink({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.small = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active, small;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final mini = box.maxWidth < 52;
      final c = context.desk;
      final fg = active ? c.ink : c.secondary;
      final link = Semantics(
        button: true,
        selected: active,
        enabled: onTap != null,
        label: label,
        child: Material(
          color: active ? c.raisedSurface : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            onTap: onTap,
            hoverColor: Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            focusColor: c.selectedSurface,
            child: ExcludeSemantics(
              child: Container(
                constraints: const BoxConstraints(minHeight: 36),
                padding: EdgeInsets.symmetric(
                  horizontal: mini ? 0 : 8,
                  vertical: 4,
                ),
                child: Row(
                  mainAxisAlignment: mini
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    Icon(
                      icon,
                      size: small ? 14 : 16,
                      color: active ? c.actionColor : c.muted,
                    ),
                    if (!mini) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: small ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: (active ? c.itemTitle : c.prose).copyWith(
                            color: onTap == null ? c.muted : fg,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: mini || small
            ? Tooltip(message: label, excludeFromSemantics: true, child: link)
            : link,
      );
    },
  );
}
