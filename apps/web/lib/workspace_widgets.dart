import 'package:flutter/material.dart';

import 'guard_theme.dart';

class WorkspaceTransition extends StatelessWidget {
  const WorkspaceTransition({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = guardMotion(context);
    if (duration == Duration.zero) return child;
    return AnimatedSize(
      duration: duration,
      alignment: Alignment.topCenter,
      curve: Curves.easeOutCubic,
      child: child,
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.level = 2, this.style});

  final String text;
  final int level;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Semantics(
    headingLevel: level,
    child: Text(text, style: style ?? Theme.of(context).textTheme.titleLarge),
  );
}

class WorkspaceCard extends StatelessWidget {
  const WorkspaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.background,
    this.border,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? background, border;

  @override
  Widget build(BuildContext context) {
    final palette = GuardPalette.of(context);
    return Material(
      color: background ?? palette.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: border ?? palette.line),
        borderRadius: BorderRadius.circular(20),
      ),
      child: SizedBox(
        width: double.infinity,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class WorkspaceNotice extends StatelessWidget {
  const WorkspaceNotice(this.text, {super.key, this.warning = false});

  final String text;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final palette = GuardPalette.of(context);
    final color = warning ? palette.warning : palette.info;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: warning ? palette.warningSurface : palette.infoSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              warning ? Icons.warning_amber_rounded : Icons.info_outline,
              color: color,
              size: 19,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(text, style: TextStyle(color: color)),
            ),
          ],
        ),
      ),
    );
  }
}

Future<T?> showWorkspaceDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showDialog<T>(
  context: context,
  animationStyle: MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(duration: Duration(milliseconds: 180)),
  builder: builder,
);

class WorkspaceDialog extends StatelessWidget {
  const WorkspaceDialog({
    super.key,
    required this.title,
    required this.icon,
    required this.body,
    this.maxWidth = 590,
  });

  final String title;
  final IconData icon;
  final Widget body;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final palette = GuardPalette.of(context);
    return Dialog(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: palette.line),
      ),
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: title,
        child: SizedBox(
          width: maxWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 8, 12),
                child: Row(
                  children: [
                    Icon(icon, color: palette.primary, size: 22),
                    const SizedBox(width: 10),
                    Expanded(child: SectionTitle(title)),
                    IconButton(
                      tooltip: 'Đóng',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
                  child: body,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WorkspaceTabs extends StatefulWidget {
  const WorkspaceTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onSelect,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  State<WorkspaceTabs> createState() => _WorkspaceTabsState();
}

class _WorkspaceTabsState extends State<WorkspaceTabs>
    with SingleTickerProviderStateMixin {
  late final _controller = TabController(
    length: widget.labels.length,
    initialIndex: widget.index,
    vsync: this,
  );

  @override
  void didUpdateWidget(WorkspaceTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) _controller.index = widget.index;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TabBar(
    controller: _controller,
    isScrollable: true,
    tabAlignment: TabAlignment.start,
    onTap: widget.onSelect,
    tabs: [for (final label in widget.labels) Tab(text: label)],
  );
}
