/// 「粘贴 sites.json」的输入弹窗：只负责收集文本，解析在 `PickupModel`。
///
/// 吃的是上游取件 App 的 `assets/sites.json` 原格式（schema 1），不是它私有的
/// `OPC1:<crc32>:<base64>` 剪贴板口令——原格式人可读，上游更新整段粘进来即可合并。
///
/// 两个「插入模板」按钮各插一条骨架（取件码 / 待取快递），与设置页「格式示例」
/// 里给的是同一份字符串（`pickupSiteTemplateJson`），手写时不用从空白框开始。
///
/// 控制器归 State 管：关窗动画没走完就 dispose 会让 TextField 撞已释放的控制器。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/domain/pickup_import.dart';
import 'package:qingdan/domain/pickup_sites.dart';

/// 返回用户粘贴的原文；取消返回 null。
Future<String?> showPickupImportDialog(BuildContext context) =>
    showDialog<String>(context: context, builder: (_) => const _PickupImportDialog());

class _PickupImportDialog extends StatefulWidget {
  const _PickupImportDialog();

  @override
  State<_PickupImportDialog> createState() => _PickupImportDialogState();
}

class _PickupImportDialogState extends State<_PickupImportDialog> {
  final TextEditingController _raw = TextEditingController();

  @override
  void dispose() {
    _raw.dispose();
    super.dispose();
  }

  /// 插入模板：框里已经有内容就并进同一份文档（合并语义），空框就整段填进去。
  ///
  /// 不能简单换行拼接——两段 `{"schema":1,…}` 拼起来不是合法 JSON，用户点两下
  /// 模板再点导入只会得到「不是合法的 JSON」。所以有内容时先解析再重写整段。
  /// 现有文本本身坏了就保留原文，不在用户没要求时覆盖他写了一半的东西。
  void _insert(PickupGroup group) {
    final String current = _raw.text;
    if (current.trim().isEmpty) {
      _raw.text = pickupSiteTemplateJson(group);
    } else {
      final String? merged = appendPickupTemplate(current, group);
      if (merged == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('框里已有的 JSON 解析不了，先把这段改好再插入')),
        );
        return;
      }
      _raw.text = merged;
    }
    _raw.selection =
        TextSelection.collapsed(offset: _raw.text.length);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('粘贴站点 JSON'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              key: const ValueKey<String>('pickup-import-text'),
              controller: _raw,
              maxLines: 10,
              minLines: 6,
              decoration: const InputDecoration(
                hintText: '{"schema":1,"sites":[{"id":"…","label":"…",'
                    '"package":"…","web":"https://…"}]}',
                hintMaxLines: 3,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: <Widget>[
                for (final PickupGroup group in PickupGroup.values)
                  TextButton.icon(
                    key: ValueKey<String>('pickup-insert-${group.name}'),
                    onPressed: () => _insert(group),
                    icon: const Icon(Icons.add, size: 16),
                    label: Text('插入${group.title}模板'),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消')),
        TextButton(
          key: const ValueKey<String>('pickup-import-confirm'),
          onPressed: () => Navigator.of(context).pop(_raw.text),
          child: const Text('导入'),
        ),
      ],
    );
  }
}
