/// 题库编辑页的表单件：普通字段、响应字段折叠区、令牌框。
///
/// 从 `answer_bank_editor.dart` 拆出来只为守 300 行上限；键名与以前一致
/// （测试与真机脚本都按这些 key 找控件）。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

/// 一栏普通输入框。
Widget bankField(String label, TextEditingController c,
    {required String key, String? hint}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: AppDimens.s8),
    child: TextField(
      key: ValueKey<String>(key),
      controller: c,
      decoration: InputDecoration(labelText: label, hintText: hint),
    ),
  );
}

/// 响应字段折叠区：只有非标准题库才需要动这几项。
class BankResponseFields extends StatelessWidget {
  const BankResponseFields({
    super.key,
    required this.dataPath,
    required this.questionField,
    required this.answerField,
    required this.explanationField,
  });

  final TextEditingController dataPath;
  final TextEditingController questionField;
  final TextEditingController answerField;
  final TextEditingController explanationField;

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      title: const Text('响应字段（非标准题库才需要改）'),
      children: <Widget>[
        bankField('数据路径（答案在最外层填 .）', dataPath, key: 'bank-data-path'),
        bankField('题干字段', questionField, key: 'bank-q-field'),
        bankField('答案字段', answerField, key: 'bank-a-field'),
        bankField('解析字段', explanationField, key: 'bank-e-field'),
      ],
    );
  }
}

/// 令牌框：只在编辑页出现，保存时写系统凭据库；已保存时不回显任何片段。
class BankTokenField extends StatelessWidget {
  const BankTokenField({
    super.key,
    required this.controller,
    required this.hasStored,
    this.label = '令牌',
  });

  final TextEditingController controller;
  final bool hasStored;
  final String label;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const ValueKey<String>('bank-token'),
      controller: controller,
      obscureText: true,
      decoration: InputDecoration(
        labelText: label,
        hintText: hasStored ? '已保存，留空则不改' : '可选',
      ),
    );
  }
}

/// 请求体模板输入区（多行）。
class BankBodyField extends StatelessWidget {
  const BankBodyField({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const ValueKey<String>('bank-body'),
      controller: controller,
      maxLines: 6,
      style: AppTypography.meta,
      decoration: const InputDecoration(border: OutlineInputBorder()),
    );
  }
}
