import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../share/phone_share.dart';
import 'panel_palette.dart';
import 'panel_surface.dart';
import 'panel_widgets.dart';
import 'qr_view.dart';

/// The code a phone scans to open what is being shared.
class ShareView extends StatelessWidget {
  const ShareView({
    super.key,
    required this.sharing,
    required this.hasMaterial,
    required this.onDone,
  });

  final PhoneShare sharing;

  /// Whether something translucent is behind this widget.
  final bool hasMaterial;

  /// Goes back to the shelf. Sharing goes on.
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      debugLabel: 'Share',
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent ||
            event.logicalKey != LogicalKeyboardKey.escape) {
          return KeyEventResult.ignored;
        }
        onDone();
        return KeyEventResult.handled;
      },
      child: PanelSurface(
        hasMaterial: hasMaterial,
        builder: (context, palette) => ListenableBuilder(
          listenable: sharing,
          builder: (context, _) => Column(
            children: [
              PanelHeader(
                'Share with a Phone',
                palette: palette,
                backLabel: 'Shelf',
                onDone: onDone,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: sharing.isSharing
                      ? _buildSharing(palette)
                      : Padding(
                          padding: const EdgeInsets.only(top: 140),
                          child: Text(
                            'Sharing has stopped.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: palette.secondaryLabel),
                          ),
                        ),
                ),
              ),
              if (sharing.isSharing)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: palette.separator)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(switch (sharing.visitors) {
                            0 => 'Waiting for a phone…',
                            1 => 'Opened on one device',
                            final count => 'Opened on $count devices',
                          }, style: TextStyle(color: palette.secondaryLabel)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      PanelButton(
                        label: 'Stop Sharing',
                        palette: palette,
                        onPressed: () {
                          sharing.stop();
                          onDone();
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSharing(PanelPalette palette) {
    final url = sharing.url;
    final problem = sharing.problem;
    final small = TextStyle(fontSize: 11.5, color: palette.secondaryLabel);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          sharing.count == 1
              ? sharing.titles.single
              : '${sharing.count} items: ${sharing.titles.join(', ')}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 12),
        if (url != null) ...[
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: 220,
                child: QrView(text: url, tooLong: const SizedBox.shrink()),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Point the phone’s camera at the code. The files open in its '
            'browser, to look at or download.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          SelectableText(url, textAlign: TextAlign.center, style: small),
        ] else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 60),
            child: Text(
              problem ?? 'Getting ready…',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: problem == null
                    ? palette.secondaryLabel
                    : palette.danger,
              ),
            ),
          ),
        const SizedBox(height: 14),
        if (sharing.addresses.length > 1 && sharing.address != null) ...[
          PanelCard(
            palette: palette,
            child: PanelChoice<ShareAddress>(
              title: 'Network',
              detail: 'Choose the one your phone is on.',
              palette: palette,
              options: {
                for (final address in sharing.addresses)
                  address: '${address.network}: ${address.address}',
              },
              value: sharing.address!,
              onChanged: sharing.use,
            ),
          ),
          const SizedBox(height: 14),
        ],
        Text(
          'Phone and computer have to be on the same Wi-Fi or network. If the '
          'page does not open, allow PasteHive in this computer’s firewall.\n\n'
          'Anyone with this code can open the files until you stop. They are '
          'sent unencrypted, so share on a network you trust. Sharing also '
          'stops after ${sharing.idleLimit.inMinutes} minutes without use, '
          'and when PasteHive quits.',
          style: small,
        ),
      ],
    );
  }
}
