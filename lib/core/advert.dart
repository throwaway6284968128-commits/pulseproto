import 'dart:typed_data';

import 'player_id.dart';

/// Company ID 0xFFFF is reserved by the Bluetooth SIG for testing. Android
/// Hiders put their phone model there (in the scan response) so the Seeker's
/// calibration log can record which phone was broadcasting.
const int testCompanyId = 0xFFFF;

/// Apple's company ID. A backgrounded iPhone advertises its service UUIDs as a
/// 128-bit hashed bitmask inside Apple manufacturer data whose first byte is
/// 0x01 (the "overflow area").
const int appleCompanyId = 0x004C;

/// One raw advertisement as delivered by the Bluetooth layer.
class RawAdvert {
  final String deviceId;
  final int rssi;
  final int atMs;
  final String? name;
  final List<String> services;
  final Map<int, Uint8List> manufacturerData;

  const RawAdvert({
    required this.deviceId,
    required this.rssi,
    required this.atMs,
    this.name,
    this.services = const [],
    this.manufacturerData = const {},
  });
}

enum IdSource {
  /// Player number read from our service UUID (Android, or iPhone on screen).
  uuid,

  /// Player number read from the local name only.
  name,

  /// Matched through a learned iPhone background bitmask (experimental).
  overflow,
}

extension IdSourceLabel on IdSource {
  String get label => switch (this) {
    IdSource.uuid => 'uuid',
    IdSource.name => 'name',
    IdSource.overflow => 'ios-background',
  };
}

/// The 16-byte iPhone overflow bitmask, or null if [ad] is not one.
Uint8List? appleOverflowBits(RawAdvert ad) {
  final p = ad.manufacturerData[appleCompanyId];
  if (p == null || p.length < 17 || p[0] != 0x01) return null;
  final bits = Uint8List.fromList(p.sublist(1, 17));
  if (bits.every((b) => b == 0)) return null;
  return bits;
}

/// The phone model an Android Hider put in its scan response, if any.
String? advertisedModel(RawAdvert ad) {
  final p = ad.manufacturerData[testCompanyId];
  if (p == null || p.isEmpty) return null;
  final s = String.fromCharCodes(p.where((c) => c >= 0x20 && c < 0x7f)).trim();
  return s.isEmpty ? null : s;
}

/// Encodes a phone model for the Android scan response (31 bytes minus the
/// 4-byte manufacturer header leaves 27; keep a margin).
Uint8List encodeModel(String model) {
  final ascii = model.codeUnits.where((c) => c >= 0x20 && c < 0x7f).toList();
  return Uint8List.fromList(ascii.take(24).toList());
}

/// Player number carried directly by [ad] (UUID first, then the name).
({int player, IdSource source})? directPlayer(RawAdvert ad) {
  for (final s in ad.services) {
    final n = playerFromUuid(s);
    if (n != null) return (player: n, source: IdSource.uuid);
  }
  final n = playerFromName(ad.name);
  if (n != null) return (player: n, source: IdSource.name);
  return null;
}

String bitsToHex(Uint8List bits) => bits.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List? hexToBits(String hex) {
  if (hex.length != 32 || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(hex)) return null;
  return Uint8List.fromList([for (var i = 0; i < 32; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);
}

int popCount(Uint8List bits) {
  var c = 0;
  for (var b in bits) {
    while (b != 0) {
      c += b & 1;
      b >>= 1;
    }
  }
  return c;
}

/// Experimental: learns which overflow-bitmask bits belong to which player.
///
/// When a phone first advertises our UUID (on screen) and then, from the same
/// Bluetooth address, starts sending an Apple overflow advert (backgrounded),
/// the bits in that overflow advert are the hashed form of that player's UUID
/// (plus possibly bits from other apps). The learner keeps the intersection of
/// every bitmask seen for a player, so stray bits fall away over time. The
/// hash depends only on the UUID, so a learned pattern works for any iPhone
/// using that player number.
class OverflowLearner {
  /// Max gap between seeing a device by UUID and its overflow advert.
  final int linkWindowMs;
  final Map<int, Uint8List> patterns = {};
  final Map<String, ({int player, int atMs})> _lastDirect = {};

  OverflowLearner({this.linkWindowMs = 20 * 60 * 1000, Map<int, Uint8List>? initial}) {
    if (initial != null) patterns.addAll(initial);
  }

  /// Notes that [deviceId] was identified as [player] at [atMs].
  void noteDirect(String deviceId, int player, int atMs) {
    _lastDirect[deviceId] = (player: player, atMs: atMs);
  }

  /// Learns from [bits] if [deviceId] was recently identified directly.
  /// Returns the player learned for, or null.
  int? learn(String deviceId, Uint8List bits, int atMs) {
    final d = _lastDirect[deviceId];
    if (d == null || atMs - d.atMs > linkWindowMs) return null;
    final old = patterns[d.player];
    if (old == null) {
      patterns[d.player] = Uint8List.fromList(bits);
    } else {
      final inter = Uint8List.fromList([for (var i = 0; i < 16; i++) old[i] & bits[i]]);
      // An empty intersection means the old pattern was wrong; start again.
      patterns[d.player] = popCount(inter) == 0 ? Uint8List.fromList(bits) : inter;
    }
    return d.player;
  }

  /// The player whose learned pattern is fully contained in [bits]. When
  /// several match, the most specific (most bits) wins; ties are ambiguous.
  int? match(Uint8List bits) {
    int? best;
    var bestCount = 0;
    var tie = false;
    patterns.forEach((player, pat) {
      final c = popCount(pat);
      if (c == 0) return;
      for (var i = 0; i < 16; i++) {
        if (bits[i] & pat[i] != pat[i]) return;
      }
      if (c > bestCount) {
        best = player;
        bestCount = c;
        tie = false;
      } else if (c == bestCount) {
        tie = true;
      }
    });
    return tie ? null : best;
  }

  Map<String, String> toJson() => {for (final e in patterns.entries) '${e.key}': bitsToHex(e.value)};

  static Map<int, Uint8List> fromJson(Map<String, dynamic> json) {
    final out = <int, Uint8List>{};
    json.forEach((k, v) {
      final n = int.tryParse(k);
      final b = v is String ? hexToBits(v) : null;
      if (n != null && b != null) out[n] = b;
    });
    return out;
  }
}

/// One advertisement attributed to a player.
class Sighting {
  final int player;
  final int rssi;
  final int atMs;
  final String deviceId;
  final IdSource source;
  final String? model;

  const Sighting({
    required this.player,
    required this.rssi,
    required this.atMs,
    required this.deviceId,
    required this.source,
    this.model,
  });
}

/// An Apple overflow advert nobody could be matched to (shown for diagnosis).
class UnknownOverflow {
  final String deviceId;
  final int rssi;
  final int atMs;
  final Uint8List bits;
  const UnknownOverflow(this.deviceId, this.rssi, this.atMs, this.bits);
}

/// Turns raw adverts into player sightings.
///
/// Identification, in order:
/// 1. Our service UUID or `PHnn` name in the advert (normal case).
/// 2. An Apple overflow advert (backgrounded iPhone, seen by Android) from a
///    device ID that was recently identified by rule 1. Phones keep their
///    Bluetooth address for several minutes, so the same ID means the same
///    phone.
/// 3. An Apple overflow advert whose bitmask matches a learned pattern
///    (experimental, works after the address has changed).
/// 4. On iPhone Seekers only ([trustUnlabeledKnownDevices]): an advert with no
///    UUID from a device recently identified by rule 1. The iPhone scan is
///    filtered to our UUIDs, so CoreBluetooth only delivers our Hiders.
///
/// Other adverts from a known phone (e.g. an iPhone's Continuity adverts) are
/// ignored on Android: they would show the phone as "detected" even if the
/// game app had stopped broadcasting.
class AdvertDecoder {
  final OverflowLearner learner;
  final bool useLearnedPatterns;
  final bool trustUnlabeledKnownDevices;

  /// How long a device ID stays linked to a player after its last sighting.
  final int identityWindowMs;
  final Map<String, ({int player, int atMs})> _known = {};

  AdvertDecoder(
    this.learner, {
    this.useLearnedPatterns = true,
    this.trustUnlabeledKnownDevices = false,
    this.identityWindowMs = 20 * 60 * 1000,
  });

  int? _knownPlayer(String deviceId, int atMs) {
    final k = _known[deviceId];
    if (k == null || atMs - k.atMs > identityWindowMs) return null;
    return k.player;
  }

  Sighting _sight(RawAdvert ad, int player, IdSource source, {String? model}) {
    _known[ad.deviceId] = (player: player, atMs: ad.atMs);
    return Sighting(player: player, rssi: ad.rssi, atMs: ad.atMs, deviceId: ad.deviceId, source: source, model: model);
  }

  /// Returns a [Sighting], an [UnknownOverflow], or null for anything else.
  Object? decode(RawAdvert ad) {
    // A backgrounded iPhone's overflow area is a 128-bit hashed bitmap, and
    // an iPhone Seeker reports every filtered UUID whose bit is set. With 99
    // player UUIDs, bits collide, so one Hider can show up as several players.
    // Never guess: use the player this device was already linked to, else
    // ignore the advert.
    final listed = {for (final u in ad.services) ?playerFromUuid(u)};
    if (listed.length > 1) {
      final known = _knownPlayer(ad.deviceId, ad.atMs);
      if (known != null && listed.contains(known)) return _sight(ad, known, IdSource.overflow);
      return null;
    }
    final d = directPlayer(ad);
    if (d != null) {
      learner.noteDirect(ad.deviceId, d.player, ad.atMs);
      return _sight(ad, d.player, d.source, model: advertisedModel(ad));
    }
    final bits = appleOverflowBits(ad);
    if (bits != null) {
      final learned = learner.learn(ad.deviceId, bits, ad.atMs);
      final p = learned ?? _knownPlayer(ad.deviceId, ad.atMs) ?? (useLearnedPatterns ? learner.match(bits) : null);
      if (p != null) return _sight(ad, p, IdSource.overflow);
      return UnknownOverflow(ad.deviceId, ad.rssi, ad.atMs, bits);
    }
    if (trustUnlabeledKnownDevices && ad.services.isEmpty) {
      final p = _knownPlayer(ad.deviceId, ad.atMs);
      if (p != null) return _sight(ad, p, IdSource.overflow);
    }
    return null;
  }

  void reset() => _known.clear();
}
