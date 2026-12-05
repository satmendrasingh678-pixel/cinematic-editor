import 'package:material_ui/material_ui.dart';

import '../../core/theme/theme.dart';
import '../../domain/entities/template.dart';

/// Poster card for one cinematic template.
///
/// Two layers: the cover art (or a deterministic gradient when the template has
/// no image yet) and a scrim that guarantees the title stays readable on any
/// photo — the contrast of `AppColors.text` on the scrim is 17.8:1.
class TemplateCard extends StatelessWidget {
  const TemplateCard({
    super.key,
    required this.template,
    required this.onTap,
    this.width = 208,
  });

  final Template template;
  final VoidCallback onTap;
  final double width;

  /// A stable hue per category so the placeholder art is different for a
  /// sci-fi look and a wedding look without shipping an image.
  static Color hueFor(TemplateCategory category) {
    switch (category) {
      case TemplateCategory.action:
        return const Color(0xFF6B3A1E);
      case TemplateCategory.scifi:
        return const Color(0xFF1B3A5C);
      case TemplateCategory.romantic:
        return const Color(0xFF5C2334);
      case TemplateCategory.wedding:
        return const Color(0xFF3F4A32);
      case TemplateCategory.crime:
        return const Color(0xFF2C2C36);
      case TemplateCategory.drama:
        return const Color(0xFF3A2C2C);
      case TemplateCategory.retro:
        return const Color(0xFF4A3B22);
      case TemplateCategory.other:
        return const Color(0xFF302A45);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${template.name}, ${template.category.label} template',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: width,
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: AppRadius.largeAll,
            boxShadow: AppShadow.level1,
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (template.hasCover)
                Image.network(
                  template.coverImageUrl!,
                  fit: BoxFit.cover,
                  // A dead URL must not remove the card; the gradient below
                  // stays visible because the image is transparent on error.
                  errorBuilder: (_, _, _) => _PlaceholderArt(
                    category: template.category,
                  ),
                )
              else
                _PlaceholderArt(category: template.category),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: AppColors.coverScrim,
                  ),
                ),
              ),
              Positioned(
                left: AppSpace.md,
                right: AppSpace.md,
                bottom: AppSpace.md,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            template.category.label.toUpperCase(),
                            style: AppType.label12.copyWith(
                              color: AppColors.accent,
                              letterSpacing: 1.1,
                            ),
                          ),
                        ),
                        if (template.isPremium)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.accent,
                              borderRadius: AppRadius.smallAll,
                            ),
                            child: Text(
                              'PRO',
                              style: AppType.numeric11Muted.copyWith(
                                color: AppColors.onAccent,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      template.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.title17,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${template.minClips}–${template.maxClips} clips',
                      style: AppType.numeric11Muted,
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
}

class _PlaceholderArt extends StatelessWidget {
  const _PlaceholderArt({required this.category});

  final TemplateCategory category;

  @override
  Widget build(BuildContext context) {
    final Color hue = TemplateCard.hueFor(category);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[hue, Color.lerp(hue, AppColors.bg, 0.65)!],
        ),
      ),
      child: Align(
        alignment: const Alignment(0.6, -0.35),
        child: Icon(
          Icons.movie_filter_outlined,
          size: 56,
          color: AppColors.text.withValues(alpha: 0.16),
        ),
      ),
    );
  }
}
