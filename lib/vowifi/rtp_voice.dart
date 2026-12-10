import 'dart:async';
import 'dart:typed_data';

import '../native/simer_ffi.dart';

class RtpVoiceEngine {
  final int localPort;
  final Future<void> Function(Uint8List rtpPacket) onSendRtp;

  Timer? _txTimer;
  int _seq = 1;
  int _ts = 0;
  final int _ssrc = 0x513E7001;
  bool _active = false;
  int _rxPackets = 0;

  RtpVoiceEngine({this.localPort = 41118, required this.onSendRtp});

  bool get isActive => _active;
  int get rxPackets => _rxPackets;

  void start({int inDevId = -1, int outDevId = -1}) {
    if (_active) return;
    _active = true;
    _rxPackets = 0;
    SimerFfi.instance.startAudio(sampleRate: 8000, inDevId: inDevId, outDevId: outDevId);
    _txTimer = Timer.periodic(const Duration(milliseconds: 20), (_) async {
      if (!_active) return;
      final pcm = SimerFfi.instance.readPcm(160);
      if (pcm.isEmpty) return;
      final encoded = encodeMuLaw(pcm);
      final pkt = _buildRtpPacket(0, encoded); // PT=0 PCMU
      await onSendRtp(pkt);
    });
  }

  void stop() {
    _active = false;
    _txTimer?.cancel();
    _txTimer = null;
    SimerFfi.instance.stopAudio();
  }

  void setMute(bool muted) => SimerFfi.instance.setAudioMute(muted);
  void playDtmf(String digit) => SimerFfi.instance.playDtmf(digit);

  void handleIncomingRtp(Uint8List rtp) {
    if (!_active || rtp.length <= 12) return;
    _rxPackets++;
    final pt = rtp[1] & 0x7F;
    final csrcCount = rtp[0] & 0x0F;
    final headerLen = 12 + csrcCount * 4;
    if (headerLen >= rtp.length) return;
    final payload = Uint8List.fromList(rtp.sublist(headerLen));
    final pcm = (pt == 8) ? decodeALaw(payload) : decodeMuLaw(payload);
    SimerFfi.instance.writePcm(pcm);
  }

  Uint8List _buildRtpPacket(int payloadType, Uint8List payload) {
    final out = Uint8List(12 + payload.length);
    out[0] = 0x80; // V=2
    out[1] = payloadType & 0x7F;
    out[2] = (_seq >> 8) & 0xFF;
    out[3] = _seq & 0xFF;
    _seq = (_seq + 1) & 0xFFFF;
    out[4] = (_ts >> 24) & 0xFF;
    out[5] = (_ts >> 16) & 0xFF;
    out[6] = (_ts >> 8) & 0xFF;
    out[7] = _ts & 0xFF;
    _ts += payload.length;
    out[8] = (_ssrc >> 24) & 0xFF;
    out[9] = (_ssrc >> 16) & 0xFF;
    out[10] = (_ssrc >> 8) & 0xFF;
    out[11] = _ssrc & 0xFF;
    out.setRange(12, out.length, payload);
    return out;
  }

  static Uint8List encodeMuLaw(Int16List pcm) {
    final out = Uint8List(pcm.length);
    for (int i = 0; i < pcm.length; i++) {
      out[i] = _linearToMuLaw(pcm[i]);
    }
    return out;
  }

  static Int16List decodeMuLaw(Uint8List ulaw) {
    final out = Int16List(ulaw.length);
    for (int i = 0; i < ulaw.length; i++) {
      out[i] = _muLawToLinear(ulaw[i]);
    }
    return out;
  }

  static Int16List decodeALaw(Uint8List alaw) {
    final out = Int16List(alaw.length);
    for (int i = 0; i < alaw.length; i++) {
      int a = alaw[i] ^ 0x55;
      int t = (a & 0x0F) << 4;
      int seg = (a & 0x70) >> 4;
      if (seg == 0) {
        t += 8;
      } else if (seg == 1) {
        t += 0x108;
      } else {
        t += 0x108;
        t <<= (seg - 1);
      }
      out[i] = ((a & 0x80) != 0) ? t : -t;
    }
    return out;
  }

  static int _linearToMuLaw(int sample) {
    const int bias = 0x84;
    int sign = (sample >> 8) & 0x80;
    if (sign != 0) sample = -sample;
    if (sample > 32635) sample = 32635;
    sample += bias;
    int exp = 7;
    for (int mask = 0x4000; (sample & mask) == 0 && exp > 0; exp--, mask >>= 1) {}
    int mantissa = (sample >> (exp + 3)) & 0x0F;
    return (~(sign | (exp << 4) | mantissa)) & 0xFF;
  }

  static int _muLawToLinear(int uVal) {
    uVal = ~uVal & 0xFF;
    int t = ((uVal & 0x0F) << 3) + 0x84;
    t <<= ((uVal & 0x70) >> 4);
    return ((uVal & 0x80) != 0) ? (0x84 - t) : (t - 0x84);
  }
}
