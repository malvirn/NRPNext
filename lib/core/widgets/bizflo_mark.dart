import 'package:flutter/material.dart';

/// Centric Auto Parts logo used as the BizFlo brand mark.
class BizFloMark extends StatelessWidget {
  const BizFloMark({super.key, this.size = 48});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size * 1.9,
        height: size,
        child: Image.asset(
          'assets/images/centric_logo.png',
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) => Icon(
            Icons.business_rounded,
            size: size * .8,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      );
}
