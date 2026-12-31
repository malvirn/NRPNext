import 'package:flutter/material.dart';

class BizFloSkeleton extends StatelessWidget {
  const BizFloSkeleton({
    super.key,
    this.width,
    this.height = 14,
    this.radius = 8,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF30394A) : const Color(0xFFE9EEF7),
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}

class BizFloLoadingState extends StatelessWidget {
  const BizFloLoadingState({super.key, this.rows = 4});
  final int rows;

  @override
  Widget build(BuildContext context) => ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        itemCount: rows,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, index) => Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const BizFloSkeleton(width: 38, height: 38, radius: 12),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BizFloSkeleton(width: 140 + (index % 2) * 50),
                      const SizedBox(height: 9),
                      const BizFloSkeleton(width: 210, height: 10),
                    ],
                  ),
                ),
                const BizFloSkeleton(width: 54, height: 22, radius: 6),
              ],
            ),
          ),
        ),
      );

  }
}

class BizFloEmptyState extends StatelessWidget {
  const BizFloEmptyState({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.inbox_outlined,
    this.action,
  });

  final String title;
  final String message;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 42, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 16),
                Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(message, style: Theme.of(context).textTheme.bodyMedium, textAlign: TextAlign.center),
                if (action != null) ...[
                  const SizedBox(height: 18),
                  action!,
                ],
              ],
            ),
          ),
        ),
      );
}

class BizFloErrorState extends StatelessWidget {
  const BizFloErrorState({
    super.key,
    required this.message,
    this.onRetry,
  });

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => BizFloEmptyState(
        title: 'Something went wrong',
        message: message,
        icon: Icons.cloud_off_outlined,
        action: onRetry == null
            ? null
            : OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
      );
}
