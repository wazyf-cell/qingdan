/// 编辑页的「粘贴配置 JSON 导入」：弹输入框、解析、把结果交回去。
///
/// 从 `answer_bank_editor.dart` 拆出来只为守 300 行上限；解析本身仍在
/// `answer_bank_import.dart`（纯逻辑、可单测），这里只做界面胶水。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_bank_import.dart';

import 'answer_bank_import_dialog.dart';

/// 导入结果：成功带回一份配置（令牌另行写凭据库），失败只带回一句话。
class BankImportOutcome {
  const BankImportOutcome({
    this.profile,
    this.token = '',
    this.warning = '',
    this.error = '',
  });

  final AnswerBankProfile? profile;
  final String token;

  /// 导入成功但不完全等价时的提示（handler 被降级之类）。
  final String warning;

  /// 非空 = 导入失败。
  final String error;

  bool get ok => profile != null && error.isEmpty;
}

/// 让用户粘一份 answererWrapper JSON；取消返回 null。
Future<BankImportOutcome?> pickAndImportBankJson(
    BuildContext context, AnswerBankProfile current) async {
  final String? text = await showBankImportDialog(context);
  if (text == null || text.trim().isEmpty) return null;
  try {
    final BankImport imported = importAnswererWrapper(text, current);
    return BankImportOutcome(
      profile: imported.profile,
      token: imported.token,
      warning: imported.warning,
    );
  } on FormatException catch (e) {
    return BankImportOutcome(error: e.message);
  }
}
