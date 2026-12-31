import '../../src/services/player.dart';
import '../../src/services/injection.dart';

class PianoPlayer {
  final PlayerService service;
  final bool globalSustain;

  PianoPlayer({required this.service, required this.globalSustain});

  Future<void> play(int midi) async {
    await service.play(midi, sustain: globalSustain);
  }

  Future<void> stop(int midi) async {
    await service.stop(midi, sustain: globalSustain);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PianoPlayer &&
          identical(service, other.service) &&
          globalSustain == other.globalSustain;

  @override
  int get hashCode => Object.hash(identityHashCode(service), globalSustain);
}

PianoPlayer usePlayer({required bool sustain}) {
  final player = getIt<PlayerService>();
  return PianoPlayer(service: player, globalSustain: sustain);
}
