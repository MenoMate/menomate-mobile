import 'package:flutter/material.dart';

class WearableControlPanel extends StatelessWidget {
  const WearableControlPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Wearable controls', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.secondaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline, color: colors.onSecondaryContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Controls are locked while the prototype undergoes safety validation.',
                    style: TextStyle(color: colors.onSecondaryContainer),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.power_settings_new),
          title: Text('Power'),
          trailing: Icon(Icons.lock_outline),
          enabled: false,
        ),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.local_fire_department_outlined),
          title: Text('Heat'),
          trailing: Icon(Icons.lock_outline),
          enabled: false,
        ),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.vibration),
          title: Text('Vibration'),
          trailing: Icon(Icons.lock_outline),
          enabled: false,
        ),
      ],
    );
  }
}
