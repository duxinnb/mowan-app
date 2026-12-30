import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/section_card.dart';
import '../../../theme/app_font_weights.dart';

class ProviderSponsorCard extends StatelessWidget {
  const ProviderSponsorCard({
    super.key,
    required this.providerKey,
    this.inline = false,
  });

  final String providerKey;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ({String description, String website, String? purchaseUrl})? info =
        switch (providerKey.toLowerCase()) {
          '轻舟api' when inline => (
            description: '',
            website: 'https://token.duxinapi.cn',
            purchaseUrl: null,
          ),
          _ => null,
        };
    if (info == null) return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;
    if (inline) {
      WidgetSpan link(String label, String url) {
        final host = Uri.parse(url).host.replaceFirst(RegExp(r'^www\.'), '');
        return WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Semantics(
            link: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _openLink(url),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: cs.onSurface,
                        fontWeight: AppFontWeights.semibold,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        host,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      LucideIcons.arrowUpRight,
                      size: 12,
                      color: cs.onSurface.withValues(alpha: .42),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SectionCard(
          radius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Text.rich(
            TextSpan(
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: cs.onSurfaceVariant,
              ),
              children: [
                if (info.description.isNotEmpty)
                  TextSpan(text: '${info.description} '),
                link(l10n.providerDetailWebsite, info.website),
                if (info.purchaseUrl case final String purchase)
                  link(l10n.providerDetailBuy, purchase),
              ],
            ),
          ),
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cs.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            info.description,
            style: TextStyle(color: cs.onSurface.withValues(alpha: 0.8)),
          ),
          const SizedBox(height: 6),
          _link(context, label: '官网：', url: info.website),
          if (info.purchaseUrl case final String purchaseUrl) ...[
            const SizedBox(height: 6),
            _link(context, label: '购买：', url: purchaseUrl),
          ],
        ],
      ),
    );
  }

  Widget _link(
    BuildContext context, {
    required String label,
    required String url,
  }) {
    final cs = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Semantics(
        link: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openLink(url),
          child: Text.rich(
            TextSpan(
              text: label,
              style: TextStyle(color: cs.onSurface.withValues(alpha: 0.8)),
              children: [
                TextSpan(
                  text: url,
                  style: TextStyle(
                    color: cs.primary,
                    fontWeight: AppFontWeights.emphasis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openLink(String url) async {
    final uri = Uri.parse(url);
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) await launchUrl(uri);
    } catch (_) {
      await launchUrl(uri);
    }
  }
}
