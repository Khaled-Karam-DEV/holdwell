import 'package:flutter/material.dart';

import 'look.dart';

/// The one strong button of a screen.
final inkFilled = FilledButton.styleFrom(
  backgroundColor: ink,
  foregroundColor: paper,
  minimumSize: const Size.fromHeight(52),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  textStyle: const TextStyle(fontFamily: 'Rubik', fontSize: 16, letterSpacing: 0, fontWeight: FontWeight.w600),
);

/// An underlined word to tap.
class InkTextButton extends StatelessWidget {
  const InkTextButton({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      foregroundColor: ink,
      textStyle: const TextStyle(
        fontFamily: 'Rubik',
        fontSize: 15,
        letterSpacing: 0,
        fontWeight: FontWeight.w600,
        decoration: TextDecoration.underline,
      ),
    ),
    child: Text(label),
  );
}
