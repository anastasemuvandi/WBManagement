import 'package:flutter/material.dart';
import '../../core/utils/formatters.dart';

class StatusChip extends StatelessWidget {
  final String status;
  final double? fontSize;

  const StatusChip({super.key, required this.status, this.fontSize});

  @override
  Widget build(BuildContext context) {
    final (color, bg) = _colors(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        statusLabel(status),
        style: TextStyle(
          color: color,
          fontSize: fontSize ?? 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  static (Color text, Color bg) _colors(String status) {
    switch (status) {
      case 'open':
        return (const Color(0xFFC62828), const Color(0xFFFFEBEE));
      case 'partial':
        return (const Color(0xFFE65100), const Color(0xFFFFF3E0));
      case 'paid':
        return (const Color(0xFF2E7D32), const Color(0xFFE8F5E9));
      case 'active':
        return (const Color(0xFF1565C0), const Color(0xFFE3F2FD));
      case 'sold':
        return (const Color(0xFF6A1B9A), const Color(0xFFF3E5F5));
      case 'disposed':
        return (Colors.grey.shade700, Colors.grey.shade100);
      default:
        return (Colors.grey.shade700, Colors.grey.shade100);
    }
  }
}
