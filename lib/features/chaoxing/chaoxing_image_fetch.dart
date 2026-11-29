/// 题内图片抓取：远程 URL → `data:image/...;base64,...`（M7.1）。
///
/// 只抓题干/选项里的图片，**不截整页**——考试预览页有姓名学号水印，整页截图会
/// 把身份一起发给第三方模型（见 M7 方案 §2.4）。单图超过 [kMaxBytes] 直接跳过，
/// 避免把巨额 base64 塞进请求。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const int kMaxBytes = 2 * 1024 * 1024;

/// 返回 data URL；失败/超限返回 null（调用方跳过该图，不影响文本作答）。
Future<String?> fetchImageAsDataUrl(String url, {HttpClient? client}) async {
  final HttpClient http = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 8));
  try {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return null;
    final HttpClientRequest req = await http.getUrl(uri);
    final HttpClientResponse res = await req.close().timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) return null;
    final String mime = res.headers.contentType?.mimeType ?? 'image/png';
    if (!mime.startsWith('image/')) return null;
    final BytesBuilder builder = BytesBuilder(copy: false);
    await for (final List<int> chunk in res.timeout(const Duration(seconds: 15))) {
      builder.add(chunk);
      if (builder.length > kMaxBytes) return null;
    }
    final Uint8List bytes = builder.takeBytes();
    if (bytes.isEmpty) return null;
    return 'data:$mime;base64,${base64Encode(bytes)}';
  } catch (_) {
    return null;
  }
}
