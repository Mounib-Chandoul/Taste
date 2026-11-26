import 'dart:io';

/// Best-effort Wi-Fi check without adding a connectivity plugin.
///
/// On Android/iOS the active network interface names are used: `wlan*`/`en*`
/// mean Wi-Fi, while `rmnet*`, `ccmni*`, `pdp_ip*` etc. are cellular. Desktop
/// platforms have no metered mobile radio, so they are treated as allowed.
Future<bool> hasWifiConnection() async {
  if (Platform.isAndroid || Platform.isIOS) {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      return interfaces.any(
        (i) => RegExp(
          r'(wlan|wi-?fi|wireless|^en[0-9]$)',
          caseSensitive: false,
        ).hasMatch(i.name),
      );
    } catch (_) {
      return false;
    }
  }
  return true;
}
