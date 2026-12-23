import 'app_settings.dart';

/// Very small EN/TR helper. The language comes from the settings page
/// (or the phone/PC language when set to "system").
bool get isTurkish => AppSettings.instance.turkish;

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
