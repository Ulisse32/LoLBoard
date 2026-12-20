import 'package:flutter/material.dart';

class LegalFooter extends StatelessWidget {
  const LegalFooter({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Text(
        "LoLBoard isn't endorsed by Riot Games and doesn't reflect the views "
        'or opinions of Riot Games or anyone officially involved in producing '
        'or managing Riot Games properties. Riot Games, and all associated '
        'properties are trademarks or registered trademarks of Riot Games, Inc.',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).hintColor,
            ),
      ),
    );
  }
}
