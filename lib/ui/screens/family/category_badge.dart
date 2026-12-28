import 'package:flutter/material.dart';
import 'family_style.dart';

class CategoryBadge extends StatelessWidget {
  final String name;
  final int colorIndex;
  final double size;

  const CategoryBadge({
    super.key,
    required this.name,
    required this.colorIndex,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    final color = categoryColor(colorIndex);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Center(
        child: Text(
          name.substring(0, 1).toUpperCase(),
          style: TextStyle(
            color: color,
            fontSize: size * 0.44,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
