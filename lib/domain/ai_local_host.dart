/// 判断一个 AI 接口基址是不是「本机/局域网」。
///
/// 用途只有一个：这类地址常常不校验鉴权（one-api、ollama、`adb reverse`
/// 出来的端口），配置里 Key 空着也能用；云服务地址则必须填 Key。
/// 纯函数、无 IO，方便单测。
library;

/// 基址指向回环或私网地址时返回 true。
///
/// 认的范围：`localhost` / `*.localhost`、`127/8`、`::1`、`10/8`、
/// `192.168/16`、`172.16/12`。其余（含空串、公网 IP、域名）一律 false。
bool isLocalBaseUrl(String baseUrl) {
  final Uri? uri = Uri.tryParse(baseUrl.trim());
  final String host = (uri?.host ?? '').toLowerCase();
  if (host.isEmpty) return false;
  if (host == 'localhost' || host.endsWith('.localhost')) return true;
  if (host == '::1' || host == '0:0:0:0:0:0:0:1') return true;
  final List<String> parts = host.split('.');
  if (parts.length != 4) return false;
  final List<int?> nums = parts.map(int.tryParse).toList();
  if (nums.any((int? n) => n == null || n < 0 || n > 255)) return false;
  final int a = nums[0]!;
  final int b = nums[1]!;
  if (a == 127) return true; // 回环
  if (a == 10) return true; // 10/8
  if (a == 192 && b == 168) return true; // 192.168/16
  if (a == 172 && b >= 16 && b <= 31) return true; // 172.16/12
  return false;
}
