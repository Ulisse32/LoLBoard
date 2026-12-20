import 'dart:ui';

/// Very small EN/TR helper for stage 1. Will be replaced by ARB files later.
final bool isTurkish = PlatformDispatcher.instance.locale.languageCode == 'tr';

String t(String en, String tr) => isTurkish ? tr : en;

String phaseLabel(String phase) {
  switch (phase) {
    case 'None':
      return t('Idle', 'Boşta');
    case 'Lobby':
      return t('In lobby', 'Lobide');
    case 'Matchmaking':
      return t('Searching for a match', 'Maç aranıyor');
    case 'ReadyCheck':
      return t('Match found!', 'Maç bulundu!');
    case 'ChampSelect':
      return t('Champion select', 'Şampiyon seçimi');
    case 'InProgress':
      return t('In game', 'Oyunda');
    case 'WaitingForStats':
    case 'PreEndOfGame':
    case 'EndOfGame':
      return t('Game ended', 'Oyun bitti');
    default:
      return phase;
  }
}
