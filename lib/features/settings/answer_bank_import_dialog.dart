/// 「粘贴 answererWrapper JSON」的输入弹窗：只负责收集文本，解析留在编辑页。
///
/// 单独成文件是为了让编辑页守住 300 行；弹窗本身无状态，测试里也能单独弹。
library;

import 'package:flutter/material.dart';

/// 返回用户粘贴的原文；取消返回 null。
Future<String?> showBankImportDialog(BuildContext context) async {
  final TextEditingController raw = TextEditingController();
  final String? text = await showDialog<String>(
    context: context,
    builder: (BuildContext ctx) => AlertDialog(
      title: const Text('粘贴 answererWrapper JSON'),
      content: TextField(
        key: const ValueKey<String>('bank-import-text'),
        controller: raw,
        maxLines: 10,
        decoration: const InputDecoration(
            hintText: '{"name":"…","url":"…","method":"post",…}'),
      ),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消')),
        TextButton(
          key: const ValueKey<String>('bank-import-confirm'),
          onPressed: () => Navigator.of(ctx).pop(raw.text),
          child: const Text('导入'),
        ),
      ],
    ),
  );
  raw.dispose();
  return text;
}
