/// How a player number travels over Bluetooth.
///
/// iPhones can only advertise a local name and a list of service UUIDs (no
/// service data and no manufacturer data), and a backgrounded iPhone drops the
/// local name. So the player number lives inside the service UUID itself,
/// which works on both platforms:
///
///   4d47c0de-7075-6c73-6568-756e7400NNNN
///                                   ^^^^ player number as 4 decimal digits
///
/// ("7075 6c73 6568 756e 74" spells "pulsehunt" in ASCII.) The base never
/// changes, so a Seeker recognises a Hider by the first 32 characters.
///
/// iPhones also put the number in the local name (`PH07`) while the app is on
/// screen; Android Hiders leave the name out because a 128-bit UUID plus a
/// name does not fit in the 31-byte advertisement.
library;

const String uuidBase = '4d47c0de-7075-6c73-6568-756e7400';
const String namePrefix = 'PH';
const int minPlayer = 1;
const int maxPlayer = 99;

bool isValidPlayer(int n) => n >= minPlayer && n <= maxPlayer;

/// Two-digit label used everywhere on screen and in the CSV, e.g. `07`.
String playerLabel(int n) => n.toString().padLeft(2, '0');

String uuidForPlayer(int n) {
  if (!isValidPlayer(n)) {
    throw ArgumentError.value(n, 'n', 'player number must be $minPlayer-$maxPlayer');
  }
  return '$uuidBase${n.toString().padLeft(4, '0')}';
}

String localNameForPlayer(int n) => '$namePrefix${playerLabel(n)}';

/// All player UUIDs. iPhone Seekers scan with this list as a filter, because
/// CoreBluetooth only reports a backgrounded iPhone's "overflow area" UUIDs to
/// scanners that ask for those exact UUIDs.
List<String> allPlayerUuids() => [for (var n = minPlayer; n <= maxPlayer; n++) uuidForPlayer(n)];

/// Returns the player number encoded in [uuid], or null if it is not ours.
int? playerFromUuid(String uuid) {
  final u = uuid.trim().toLowerCase();
  if (u.length != 36 || !u.startsWith(uuidBase)) return null;
  final digits = u.substring(uuidBase.length);
  if (!RegExp(r'^\d{4}$').hasMatch(digits)) return null;
  final n = int.parse(digits);
  return isValidPlayer(n) ? n : null;
}

/// Returns the player number in a local name such as `PH07`, or null.
int? playerFromName(String? name) {
  if (name == null) return null;
  final m = RegExp(r'^PH(\d{1,2})$').firstMatch(name.trim().toUpperCase());
  if (m == null) return null;
  final n = int.parse(m.group(1)!);
  return isValidPlayer(n) ? n : null;
}

/// Parses user input like "7", "07" or " 42 ". Returns null if invalid.
int? parsePlayerInput(String text) {
  final t = text.trim();
  if (!RegExp(r'^\d{1,2}$').hasMatch(t)) return null;
  final n = int.parse(t);
  return isValidPlayer(n) ? n : null;
}
