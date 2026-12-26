import 'package:flutter/cupertino.dart';

import 'panel_palette.dart';
import 'panel_surface.dart';

/// The top of every view but the list: its name, and the way back.
class PanelHeader extends StatelessWidget {
  const PanelHeader(
    this.title, {
    super.key,
    required this.palette,
    required this.onDone,
    this.backLabel = 'Clipboard',
  });

  final String title;
  final PanelPalette palette;
  final VoidCallback onDone;

  /// Where [onDone] goes.
  final String backLabel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: PanelButton(
              label: backLabel,
              icon: CupertinoIcons.chevron_left,
              palette: palette,
              onPressed: onDone,
            ),
          ),
          Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// The heading over a card.
class PanelSectionLabel extends StatelessWidget {
  const PanelSectionLabel(this.text, {super.key, required this.palette});

  final String text;
  final PanelPalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: palette.secondaryLabel,
          ),
        ),
      ),
    );
  }
}

/// A rounded group of related controls.
class PanelCard extends StatelessWidget {
  const PanelCard({
    super.key,
    required this.palette,
    required this.child,
    this.emphasized = false,
  });

  final PanelPalette palette;
  final Widget child;

  /// Stands out from the other cards: there is something here to act on.
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: emphasized ? palette.rowSelected : palette.rowHover,
        borderRadius: BorderRadius.circular(12),
        border: emphasized ? Border.all(color: palette.accent) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: child,
      ),
    );
  }
}

/// A thin line between the rows of a card.
class PanelDivider extends StatelessWidget {
  const PanelDivider({super.key, required this.palette, this.space = 9});

  final PanelPalette palette;
  final double space;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: space),
      child: SizedBox(height: 1, child: ColoredBox(color: palette.separator)),
    );
  }
}

/// A switch with what it does next to it.
class PanelSwitchRow extends StatelessWidget {
  const PanelSwitchRow({
    super.key,
    required this.title,
    required this.palette,
    required this.value,
    required this.onChanged,
    this.detail,
  });

  final String title;
  final String? detail;
  final PanelPalette palette;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title),
              if (detail != null)
                Text(
                  detail!,
                  style: TextStyle(fontSize: 11, color: palette.secondaryLabel),
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Semantics(
          label: title,
          child: CupertinoSwitch(
            value: value,
            activeTrackColor: palette.accent,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

/// A row of capsules of which one is chosen.
class PanelChoice<T> extends StatelessWidget {
  const PanelChoice({
    super.key,
    required this.title,
    required this.palette,
    required this.options,
    required this.value,
    required this.onChanged,
    this.detail,
  });

  final String title;
  final String? detail;
  final PanelPalette palette;

  /// What can be chosen, and what each is called.
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title),
        if (detail != null)
          Text(
            detail!,
            style: TextStyle(fontSize: 11, color: palette.secondaryLabel),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(key: option, value: label) in options.entries)
              Semantics(
                selected: option == value,
                inMutuallyExclusiveGroup: true,
                child: PanelButton(
                  key: ValueKey((title, option)),
                  label: label,
                  palette: palette,
                  style: option == value
                      ? PanelButtonStyle.prominent
                      : PanelButtonStyle.plain,
                  compact: true,
                  onPressed: () => onChanged(option),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
