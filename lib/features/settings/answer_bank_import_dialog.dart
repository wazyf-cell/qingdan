/// 「粘贴 answererWrapper JSON」的输入弹窗：只负责收集文本，解析留在编辑页。
///
/// 单独成文件是为了让编辑页守住 300 行；弹窗本身无状态，测试里也能单独弹。
library;

import 'package:flutter/material.dart';

/// 返回用户粘贴的原文；取消返回 null。
Future<String?> showBankImportDialog(BuildContext context) =>
    showDialog<String>(context: context, builder: (_) => const _ImportDialog());

/// 控制器归自己管：关窗动画还没走完就 dispose 会让 TextField 撞已释放的
/// 控制器（widget 测试实测报 "build scope unexpectedly does not contain
/// that widget"），所以放进 State 里按生命周期释放。
class _ImportDialog extends StatefulWidget {
  const _ImportDialog();

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  final TextEditingController _raw = TextEditingController();

  @override
  void dispose() {
    _raw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('粘贴 answererWrapper JSON'),
      content: TextField(
        key: const ValueKey<String>('bank-import-text'),
        controller: _raw,
        maxLines: 10,
        decoration: const InputDecoration(
            hintText: '{"name":"…","url":"…","method":"post",…}'),
      ),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消')),
        TextButton(
          key: const ValueKey<String>('bank-import-confirm'),
          onPressed: () => Navigator.of(context).pop(_raw.text),
          child: const Text('导入'),
        ),
      ],
    );
  }
}
