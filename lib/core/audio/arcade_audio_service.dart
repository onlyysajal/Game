import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';

enum ArcadeSfx {
  tap,
  move,
  flip,
  score,
  capture,
  error,
  win,
  lose,
  tick,
}

/// 100% offline synthesized WAV audio service for SFX and ambient music.
class ArcadeAudioService {
  ArcadeAudioService._();

  static final ArcadeAudioService instance = ArcadeAudioService._();

  final Map<ArcadeSfx, Uint8List> _sfxCache = <ArcadeSfx, Uint8List>{};
  Uint8List? _musicWav;
  AudioPlayer? _sfxPlayer;
  AudioPlayer? _musicPlayer;
  bool _soundEnabled = true;
  bool _musicEnabled = true;
  bool _musicStarted = false;
  bool _disabledByPlatformError = false;

  bool get soundEnabled => _soundEnabled;
  bool get musicEnabled => _musicEnabled;

  void configure({
    required bool soundEnabled,
    required bool musicEnabled,
  }) {
    _soundEnabled = soundEnabled;
    final musicChanged = _musicEnabled != musicEnabled;
    _musicEnabled = musicEnabled;

    if (musicChanged) {
      if (_musicEnabled) {
        startMusicIfEnabled();
      } else {
        stopMusic();
      }
    }
  }

  Future<void> playSfx(ArcadeSfx sfx) async {
    if (!_soundEnabled || _disabledByPlatformError) return;
    try {
      _sfxPlayer ??= AudioPlayer()..setReleaseMode(ReleaseMode.stop);
      final bytes = _sfxCache.putIfAbsent(sfx, () => _buildSfxWav(sfx));
      await _sfxPlayer!.stop();
      await _sfxPlayer!.setVolume(0.45);
      await _sfxPlayer!.play(BytesSource(bytes));
    } catch (_) {
      // Safe fallback in headless tests or unsupported audio backends.
      _disabledByPlatformError = true;
    }
  }

  Future<void> startMusicIfEnabled() async {
    if (!_musicEnabled || _musicStarted || _disabledByPlatformError) return;
    try {
      _musicPlayer ??= AudioPlayer()..setReleaseMode(ReleaseMode.loop);
      _musicWav ??= _buildAmbientLoopWav();
      await _musicPlayer!.setVolume(0.16);
      await _musicPlayer!.play(BytesSource(_musicWav!));
      _musicStarted = true;
    } catch (_) {
      _disabledByPlatformError = true;
    }
  }

  Future<void> stopMusic() async {
    _musicStarted = false;
    try {
      await _musicPlayer?.stop();
    } catch (_) {
      // Ignore in test environments.
    }
  }

  Uint8List _buildSfxWav(ArcadeSfx sfx) {
    switch (sfx) {
      case ArcadeSfx.tap:
        return _encodeToneSequence(<_ToneNote>[
          const _ToneNote(freq: 620, durationMs: 42, volume: 0.35),
        ]);
      case ArcadeSfx.move:
        return _encodeToneSequence(<_ToneNote>[
          const _ToneNote(freq: 440, durationMs: 48, volume: 0.32),
          const _ToneNote(freq: 560, durationMs: 42, volume: 0.25),
        ]);
      case ArcadeSfx.flip:
        return _encodeToneSequence(<_ToneNote>[
          const _ToneNote(freq: 520, durationMs: 36, volume: 0.28),
          const _ToneNote(freq: 760, durationMs: 48, volume: 0.28),
        ]);
      case ArcadeSfx.score:
        return _encodeToneSequence(<_ToneNote>[
          const _ToneNote(freq: 587, durationMs: 65, volume: 0.4),
          const _ToneNote(freq: 880, durationMs: 95, volume: 0.42),
        ]);
      case ArcadeSfx.capture:
        return _encodeToneSequence(<_ToneNote>[
          const _ToneNote(freq: 330, durationMs: 55, volume: 0.42),
          const _ToneNote(freq: 494, durationMs: 60, volume: 0.42),
          const _ToneNote(freq: 659, durationMs: 85, volume: 0.38),
        ]);
      case ArcadeSfx.error:
        return _encodeToneSequence(<_ToneNote>[
          const _ToneNote(freq: 210, durationMs: 90, volume: 0.4),
          const _ToneNote(freq: 165, durationMs: 110, volume: 0.35),
        ]);
      case ArcadeSfx.win:
        return _encodeToneSequence(<_ToneNote>[
          const _ToneNote(freq: 523.25, durationMs: 90, volume: 0.42),
          const _ToneNote(freq: 659.25, durationMs: 90, volume: 0.42),
          const _ToneNote(freq: 783.99, durationMs: 100, volume: 0.42),
          const _ToneNote(freq: 1046.5, durationMs: 210, volume: 0.45),
        ]);
      case ArcadeSfx.lose:
        return _encodeToneSequence(<_ToneNote>[
          const _ToneNote(freq: 392, durationMs: 110, volume: 0.36),
          const _ToneNote(freq: 311, durationMs: 120, volume: 0.36),
          const _ToneNote(freq: 247, durationMs: 190, volume: 0.34),
        ]);
      case ArcadeSfx.tick:
        return _encodeToneSequence(<_ToneNote>[
          const _ToneNote(freq: 840, durationMs: 28, volume: 0.25),
        ]);
    }
  }

  Uint8List _buildAmbientLoopWav() {
    // Gentle 4-second pentatonic synth pad loop at 16 kHz mono 16-bit PCM.
    const sampleRate = 16000;
    const totalSeconds = 4;
    const numSamples = sampleRate * totalSeconds;
    const chord = <double>[220.0, 261.63, 329.63, 392.0];
    final pcm = Int16List(numSamples);

    for (int i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      final noteIdx = (t ~/ 1.0) % chord.length;
      final baseFreq = chord[noteIdx];
      final localT = t - (t ~/ 1.0);
      final env = math.sin(math.pi * localT).clamp(0.0, 1.0);
      final sample = (0.55 * math.sin(2 * math.pi * baseFreq * t) +
              0.25 * math.sin(2 * math.pi * (baseFreq * 1.5) * t)) *
          env *
          0.18;
      pcm[i] = (sample * 32767).round().clamp(-32767, 32767);
    }

    return _wrapPcm16Wav(pcm, sampleRate);
  }

  Uint8List _encodeToneSequence(List<_ToneNote> notes) {
    const sampleRate = 16000;
    int totalSamples = 0;
    for (final n in notes) {
      totalSamples += (sampleRate * n.durationMs) ~/ 1000;
    }
    final pcm = Int16List(totalSamples);
    int cursor = 0;

    for (final note in notes) {
      final count = (sampleRate * note.durationMs) ~/ 1000;
      for (int i = 0; i < count; i++) {
        final progress = i / math.max(1, count);
        final env = (1.0 - progress) * (progress < 0.08 ? progress / 0.08 : 1.0);
        final val = math.sin(2 * math.pi * note.freq * (i / sampleRate)) *
            note.volume *
            env;
        pcm[cursor++] = (val * 32767).round().clamp(-32767, 32767);
      }
    }
    return _wrapPcm16Wav(pcm, sampleRate);
  }

  Uint8List _wrapPcm16Wav(Int16List samples, int sampleRate) {
    final dataSize = samples.length * 2;
    final header = ByteData(44 + dataSize);
    // RIFF
    header.setUint8(0, 0x52);
    header.setUint8(1, 0x49);
    header.setUint8(2, 0x46);
    header.setUint8(3, 0x46);
    header.setUint32(4, 36 + dataSize, Endian.little);
    // WAVE
    header.setUint8(8, 0x57);
    header.setUint8(9, 0x41);
    header.setUint8(10, 0x56);
    header.setUint8(11, 0x45);
    // fmt
    header.setUint8(12, 0x66);
    header.setUint8(13, 0x6D);
    header.setUint8(14, 0x74);
    header.setUint8(15, 0x20);
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little); // PCM
    header.setUint16(22, 1, Endian.little); // Mono
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, sampleRate * 2, Endian.little);
    header.setUint16(32, 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    // data
    header.setUint8(36, 0x64);
    header.setUint8(37, 0x61);
    header.setUint8(38, 0x74);
    header.setUint8(39, 0x61);
    header.setUint32(40, dataSize, Endian.little);

    for (int i = 0; i < samples.length; i++) {
      header.setInt16(44 + i * 2, samples[i], Endian.little);
    }
    return header.buffer.asUint8List();
  }
}

class _ToneNote {
  const _ToneNote({
    required this.freq,
    required this.durationMs,
    required this.volume,
  });

  final double freq;
  final int durationMs;
  final double volume;
}
