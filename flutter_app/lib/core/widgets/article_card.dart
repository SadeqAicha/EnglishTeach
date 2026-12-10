import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../api/api_client.dart';
import '../theme/app_theme.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Curated fallback gradients for article covers when no photo is uploaded
// ─────────────────────────────────────────────────────────────────────────────

class CoverGradients {
  static const LinearGradient lesson = AppTheme.headerGradient;

  static const LinearGradient quiz = LinearGradient(
    colors: [Color(0xFF059669), Color(0xFF10B981), Color(0xFF34D399)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient expired = LinearGradient(
    colors: [Color(0xFF64748B), Color(0xFF94A3B8)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const List<LinearGradient> _classPalette = [
    LinearGradient(
      colors: [Color(0xFF1E3A8A), Color(0xFF2563EB), Color(0xFF60A5FA)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    LinearGradient(
      colors: [Color(0xFF312E81), Color(0xFF4F46E5), Color(0xFF818CF8)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    LinearGradient(
      colors: [Color(0xFF0F766E), Color(0xFF0D9488), Color(0xFF2DD4BF)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    LinearGradient(
      colors: [Color(0xFF0369A1), Color(0xFF0284C7), Color(0xFF38BDF8)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
  ];

  static LinearGradient forClass(String seed) {
    if (seed.isEmpty) return _classPalette.first;
    final hash = seed.codeUnits.fold<int>(0, (acc, c) => acc + c);
    return _classPalette[hash % _classPalette.length];
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CoverBadge — frosted/high-contrast pill overlaid on cover banners
// ─────────────────────────────────────────────────────────────────────────────

class CoverBadge extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color backgroundColor;
  final Color textColor;

  const CoverBadge({
    super.key,
    required this.label,
    this.icon,
    this.backgroundColor = const Color(0xE6FFFFFF),
    this.textColor = AppTheme.primaryDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(50),
        boxShadow: const [
          BoxShadow(color: Color(0x1F000000), blurRadius: 8, offset: Offset(0, 2)),
        ],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          Icon(icon, size: 12, color: textColor),
          const SizedBox(width: 4),
        ],
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: textColor,
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CoverVisual — article-style banner image with illustrated gradient fallback
// ─────────────────────────────────────────────────────────────────────────────

class CoverVisual extends StatelessWidget {
  final String? imageUrl;
  final Uint8List? localBytes;
  final double height;
  final LinearGradient gradient;
  final IconData fallbackIcon;
  final Widget? topLeft;
  final Widget? topRight;
  final Widget? bottomLeft;
  final Widget? bottomRight;
  final BorderRadius borderRadius;

  const CoverVisual({
    super.key,
    this.imageUrl,
    this.localBytes,
    this.height = 128,
    this.gradient = CoverGradients.lesson,
    this.fallbackIcon = Icons.menu_book_rounded,
    this.topLeft,
    this.topRight,
    this.bottomLeft,
    this.bottomRight,
    this.borderRadius = BorderRadius.zero,
  });

  @override
  Widget build(BuildContext context) {
    final resolved = resolveMediaUrl(imageUrl);
    final hasLocal = localBytes != null && localBytes!.isNotEmpty;
    final hasNetwork = resolved != null;

    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasLocal)
              Image.memory(
                localBytes!,
                fit: BoxFit.cover,
              )
            else if (hasNetwork)
              Image.network(
                resolved,
                fit: BoxFit.cover,
                loadingBuilder: (ctx, child, progress) {
                  if (progress == null) return child;
                  return _FallbackBanner(gradient: gradient, icon: fallbackIcon);
                },
                errorBuilder: (_, __, ___) =>
                    _FallbackBanner(gradient: gradient, icon: fallbackIcon),
              )
            else
              _FallbackBanner(gradient: gradient, icon: fallbackIcon),

            // Subtle scrim over photos so overlaid badges stay readable
            if (hasLocal || hasNetwork)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withAlpha(75),
                      Colors.transparent,
                      Colors.black.withAlpha(90),
                    ],
                    stops: const [0.0, 0.45, 1.0],
                  ),
                ),
              ),

            if (topLeft != null || topRight != null)
              Positioned(
                top: 10,
                left: 12,
                right: 12,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (topLeft != null) topLeft!,
                    const Spacer(),
                    if (topRight != null) topRight!,
                  ],
                ),
              ),

            if (bottomLeft != null || bottomRight != null)
              Positioned(
                bottom: 10,
                left: 12,
                right: 12,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (bottomLeft != null) bottomLeft!,
                    const Spacer(),
                    if (bottomRight != null) bottomRight!,
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FallbackBanner extends StatelessWidget {
  final LinearGradient gradient;
  final IconData icon;
  const _FallbackBanner({required this.gradient, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(gradient: gradient),
      child: Stack(
        children: [
          Positioned(
            right: -24,
            top: -28,
            child: Container(
              width: 128,
              height: 128,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withAlpha(24),
              ),
            ),
          ),
          Positioned(
            left: -18,
            bottom: -36,
            child: Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withAlpha(18),
              ),
            ),
          ),
          Positioned(
            right: 18,
            bottom: 10,
            child: Icon(
              icon,
              size: 62,
              color: Colors.white.withAlpha(36),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// ArticleCard — editorial card with cover image on top & clean typography below
// ─────────────────────────────────────────────────────────────────────────────

class ArticleCard extends StatelessWidget {
  final String? coverImageUrl;
  final LinearGradient coverGradient;
  final IconData fallbackIcon;
  final double coverHeight;
  final Widget? coverTopLeft;
  final Widget? coverTopRight;
  final Widget? coverBottomLeft;
  final Widget? coverBottomRight;

  final String? eyebrow;
  final IconData? eyebrowIcon;
  final Color eyebrowColor;
  final String title;
  final String? description;
  final List<Widget> tags;
  final Widget? footerLeft;
  final Widget? footerRight;
  final Widget? bottomActionBar;
  final VoidCallback? onTap;
  final double radius;

  const ArticleCard({
    super.key,
    this.coverImageUrl,
    this.coverGradient = CoverGradients.lesson,
    this.fallbackIcon = Icons.menu_book_rounded,
    this.coverHeight = 124,
    this.coverTopLeft,
    this.coverTopRight,
    this.coverBottomLeft,
    this.coverBottomRight,
    this.eyebrow,
    this.eyebrowIcon,
    this.eyebrowColor = AppTheme.primary,
    required this.title,
    this.description,
    this.tags = const [],
    this.footerLeft,
    this.footerRight,
    this.bottomActionBar,
    this.onTap,
    this.radius = 20,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: AppTheme.softShadow,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CoverVisual(
                imageUrl: coverImageUrl,
                height: coverHeight,
                gradient: coverGradient,
                fallbackIcon: fallbackIcon,
                topLeft: coverTopLeft,
                topRight: coverTopRight,
                bottomLeft: coverBottomLeft,
                bottomRight: coverBottomRight,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (eyebrow != null && eyebrow!.isNotEmpty) ...[
                      Row(children: [
                        if (eyebrowIcon != null) ...[
                          Icon(eyebrowIcon, size: 13, color: eyebrowColor),
                          const SizedBox(width: 5),
                        ],
                        Expanded(
                          child: Text(
                            eyebrow!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: eyebrowColor,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primaryDark,
                        height: 1.28,
                      ),
                    ),
                    if (description != null && description!.trim().isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        description!.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppTheme.mutedForeground,
                          height: 1.4,
                        ),
                      ),
                    ],
                    if (tags.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(spacing: 6, runSpacing: 6, children: tags),
                    ],
                    if (footerLeft != null || footerRight != null) ...[
                      const SizedBox(height: 12),
                      Row(children: [
                        if (footerLeft != null) Expanded(child: footerLeft!),
                        if (footerRight != null) footerRight!,
                      ]),
                    ],
                  ],
                ),
              ),
              if (bottomActionBar != null) bottomActionBar!,
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CardMenuPill — compact translucent menu button for cover corners
// ─────────────────────────────────────────────────────────────────────────────

class CardMenuPill extends StatelessWidget {
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const CardMenuPill({super.key, this.onEdit, this.onDelete});

  @override
  Widget build(BuildContext context) {
    if (onEdit == null && onDelete == null) return const SizedBox.shrink();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {}, // Prevent card GestureDetector from intercepting menu taps
      child: Material(
        color: Colors.black.withAlpha(110),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: PopupMenuButton<String>(
          padding: EdgeInsets.zero,
          tooltip: 'Options',
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          itemBuilder: (_) => [
            if (onEdit != null)
              const PopupMenuItem(
                value: 'edit',
                child: Row(children: [
                  Icon(Icons.edit_outlined, size: 18, color: AppTheme.primaryDark),
                  SizedBox(width: 8),
                  Text('Edit', style: TextStyle(color: AppTheme.primaryDark)),
                ]),
              ),
            if (onDelete != null)
              const PopupMenuItem(
                value: 'delete',
                child: Row(children: [
                  Icon(Icons.delete_outline_rounded, size: 18, color: AppTheme.destructive),
                  SizedBox(width: 8),
                  Text('Delete', style: TextStyle(color: AppTheme.destructive)),
                ]),
              ),
          ],
          onSelected: (v) {
            if (v == 'edit') onEdit?.call();
            if (v == 'delete') onDelete?.call();
          },
          child: const SizedBox(
            width: 34,
            height: 34,
            child: Center(
              child: Icon(Icons.more_horiz_rounded, size: 18, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CoverPickerCard — teacher cover selector (preview + upload/remove actions)
// ─────────────────────────────────────────────────────────────────────────────

class CoverPickerCard extends StatelessWidget {
  final String? imageUrl;
  final Uint8List? localBytes;
  final LinearGradient fallbackGradient;
  final IconData fallbackIcon;
  final bool uploading;
  final void Function(Uint8List bytes, String filename) onPicked;
  final VoidCallback? onRemoved;

  const CoverPickerCard({
    super.key,
    this.imageUrl,
    this.localBytes,
    this.fallbackGradient = CoverGradients.lesson,
    this.fallbackIcon = Icons.image_outlined,
    this.uploading = false,
    required this.onPicked,
    this.onRemoved,
  });

  bool get _hasCover =>
      (localBytes != null && localBytes!.isNotEmpty) ||
      (imageUrl != null && imageUrl!.trim().isNotEmpty);

  Future<void> _pick(BuildContext context) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    if (file.bytes == null || file.bytes!.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not read the selected image.')),
        );
      }
      return;
    }
    onPicked(file.bytes!, file.name);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              CoverVisual(
                imageUrl: imageUrl,
                localBytes: localBytes,
                height: 140,
                gradient: fallbackGradient,
                fallbackIcon: fallbackIcon,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(19)),
                topLeft: CoverBadge(
                  label: _hasCover ? 'Custom cover' : 'Default cover',
                  icon: Icons.photo_outlined,
                ),
              ),
              if (uploading)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withAlpha(110),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(19)),
                    ),
                    child: const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: uploading ? null : () => _pick(context),
                  icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                  label: Text(_hasCover ? 'Change image' : 'Add cover image'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              if (_hasCover && onRemoved != null) ...[
                const SizedBox(width: 8),
                IconButton(
                  onPressed: uploading ? null : onRemoved,
                  tooltip: 'Remove cover',
                  icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.destructive),
                  style: IconButton.styleFrom(
                    backgroundColor: AppTheme.destructiveSoft,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ]),
          ),
        ],
      ),
    );
  }
}
