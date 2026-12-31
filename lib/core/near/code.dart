import 'dart:io';

/// Whether an address is on the local network. yfcm talks to no other.
bool isNear(InternetAddress a) {
  final r = a.rawAddress;
  if (a.type == InternetAddressType.IPv6) {
    // Inside of IPv6 an old address can be written as well.
    if (r.take(10).every((b) => b == 0) && r[10] == 255 && r[11] == 255) {
      return isNear(InternetAddress.fromRawAddress(r.sublist(12)));
    }
    return a.isLoopback || (r[0] == 0xfe && r[1] & 0xc0 == 0x80) || r[0] & 0xfe == 0xfc;
  }
  if (a.type != InternetAddressType.IPv4) return false;
  return a.isLoopback ||
      r[0] == 10 ||
      (r[0] == 172 && r[1] >= 16 && r[1] < 32) ||
      (r[0] == 192 && r[1] == 168) ||
      (r[0] == 169 && r[1] == 254);
}

/// The addresses of this device on local networks, the most likely one first. Without a network only itself.
Future<List<InternetAddress>> myAddresses() async {
  final found = <(int, InternetAddress)>[];
  final all = await NetworkInterface.list(type: InternetAddressType.IPv4).onError((_, _) => const []);
  for (final i in all) {
    // Networks that live inside of this computer, and tunnels.
    if (RegExp(r'^(docker|br-|veth|virbr|vmnet|vboxnet|utun|tun|tap|wg|zt|tailscale)|virtual|vEthernet')
        .hasMatch(i.name)) {
      continue;
    }
    for (final a in i.addresses) {
      if (!isNear(a) || a.isLoopback) continue;
      final r = a.rawAddress;
      found.add((r[0] == 192 ? 0 : (r[0] == 10 ? 1 : (r[0] == 172 ? 2 : 3)), a));
    }
  }
  found.sort((a, b) => a.$1.compareTo(b.$1));
  return found.isEmpty ? [InternetAddress.loopbackIPv4] : [for (final f in found) f.$2];
}

/// What one device shows and the other one is given. Typed it is nine digits: three say where the device is in the
/// network, six are the secret. As a picture it holds the whole way.
class NearCode {
  const NearCode({required this.digits, this.last, this.at = const [], this.port = firstPort, this.purpose});

  /// Free for everybody, and used by nothing that is known.
  static const firstPort = 47130;

  /// When a port is taken, the next one.
  static const ports = 4;

  final String digits;

  /// The last part of the address, from typed digits.
  final int? last;
  final List<InternetAddress> at;
  final int port;
  final String? purpose;

  String get typed {
    final n = '${last ?? at.first.rawAddress.last}'.padLeft(3, '0');
    return '$n ${digits.substring(0, 3)} ${digits.substring(3)}';
  }

  /// For the picture. Starts like the other links of yfcm.
  String get link => 'yfcm:near/${purpose ?? 'any'}/$digits/$port/${at.map((a) => a.address).join(',')}';

  static NearCode? read(String said) {
    final text = said.trim();
    final link = RegExp(r'^yfcm:(?://)?near/([a-z]+)/(\d{6})/(\d{1,5})/([0-9a-fA-F.:,]+)$').firstMatch(text);
    if (link != null) {
      final port = int.parse(link[3]!);
      final at = [
        for (final a in link[4]!.split(',').map(InternetAddress.tryParse))
          if (a != null && isNear(a)) a,
      ];
      if (at.isEmpty || port < 1024 || port > 65535) return null;
      return NearCode(digits: link[2]!, at: at, port: port, purpose: link[1] == 'any' ? null : link[1]);
    }
    final digits = text.replaceAll(RegExp(r'[\s.\-]'), '');
    if (!RegExp(r'^\d{9}$').hasMatch(digits)) return null;
    final last = int.parse(digits.substring(0, 3));
    return last > 255 ? null : NearCode(digits: digits.substring(3), last: last);
  }
}
