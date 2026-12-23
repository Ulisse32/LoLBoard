/// Built-in quick rune presets that can be applied directly to the League Client.
class RunePreset {
  const RunePreset({
    required this.id,
    required this.enName,
    required this.trName,
    required this.enRole,
    required this.trRole,
    required this.primaryStyleId,
    required this.subStyleId,
    required this.selectedPerkIds,
  });

  final String id;
  final String enName;
  final String trName;
  final String enRole;
  final String trRole;
  final int primaryStyleId;
  final int subStyleId;
  final List<int> selectedPerkIds;
}

const List<RunePreset> kRunePresets = [
  RunePreset(
    id: 'conqueror',
    enName: 'Conqueror',
    trName: 'Yenilmez',
    enRole: 'Fighter / Bruiser',
    trRole: 'Dövüşçü',
    primaryStyleId: 8000, // Precision
    subStyleId: 8400, // Resolve
    selectedPerkIds: [8010, 9111, 9104, 8299, 8473, 8451, 5005, 5008, 5001],
  ),
  RunePreset(
    id: 'lethal_tempo',
    enName: 'Lethal Tempo',
    trName: 'Ölümcül Tempo',
    enRole: 'Marksman / Attack Speed',
    trRole: 'Nişancı / Saldırı Hızı',
    primaryStyleId: 8000, // Precision
    subStyleId: 8300, // Inspiration
    selectedPerkIds: [8008, 9111, 9104, 8014, 8304, 8345, 5005, 5008, 5011],
  ),
  RunePreset(
    id: 'arcane_comet',
    enName: 'Arcane Comet',
    trName: 'Sihirli Yıldız',
    enRole: 'Mage / Poke',
    trRole: 'Büyücü / Dürtme',
    primaryStyleId: 8200, // Sorcery
    subStyleId: 8300, // Inspiration
    selectedPerkIds: [8229, 8226, 8210, 8237, 8345, 8347, 5008, 5008, 5001],
  ),
  RunePreset(
    id: 'grasp',
    enName: 'Grasp of the Undying',
    trName: 'Hortlağın Pençesi',
    enRole: 'Tank / Top Lane',
    trRole: 'Tank / Üst Koridor',
    primaryStyleId: 8400, // Resolve
    subStyleId: 8000, // Precision
    selectedPerkIds: [8437, 8446, 8444, 8451, 9111, 9105, 5007, 5008, 5001],
  ),
  RunePreset(
    id: 'fleet_footwork',
    enName: 'Fleet Footwork',
    trName: 'Ayağı Çabuk',
    enRole: 'Sustain / Mobility',
    trRole: 'Hayatta Kalma / Hareket',
    primaryStyleId: 8000, // Precision
    subStyleId: 8400, // Resolve
    selectedPerkIds: [8021, 9101, 9104, 8014, 8444, 8451, 5005, 5008, 5011],
  ),
];

String runeStyleName(int styleId, {required bool turkish}) {
  switch (styleId) {
    case 8000:
      return turkish ? 'İsabet' : 'Precision';
    case 8100:
      return turkish ? 'Hakimiyet' : 'Domination';
    case 8200:
      return turkish ? 'Büyücülük' : 'Sorcery';
    case 8300:
      return turkish ? 'İlham' : 'Inspiration';
    case 8400:
      return turkish ? 'Azim' : 'Resolve';
    default:
      return '$styleId';
  }
}

RunePreset? findRunePreset(String id) {
  for (final p in kRunePresets) {
    if (p.id == id) return p;
  }
  return null;
}
