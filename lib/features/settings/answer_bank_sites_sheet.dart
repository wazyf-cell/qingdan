/// 「常见题库网站」弹层：能一键预填的给「模板」，其余只能「打开」去网页查。
///
/// 从 `answer_bank_section.dart` 拆出来只为守 300 行上限；行为不变。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/domain/answer_bank_presets.dart';
import 'package:qingdan/platform/system_intents.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'answer_bank_editor.dart';
import 'answer_bank_model.dart';

Future<void> showBankSitesSheet(BuildContext pageContext) {
  // Provider 在本页的上面，弹层是新的路由、读不到它：这里先把 model 取出来，
  // 再把「本页的 context」一并交给模板按钮用，别在弹层里 context.read。
  final AnswerBankModel model = pageContext.read<AnswerBankModel>();
  return showModalBottomSheet<void>(
    context: pageContext,
    isScrollControlled: true,
    builder: (BuildContext ctx) => _SitesSheet(model: model, page: pageContext),
  );
}

class _SitesSheet extends StatelessWidget {
  const _SitesSheet({required this.model, required this.page});

  final AnswerBankModel model;
  final BuildContext page;

  @override
  Widget build(BuildContext context) {
    final AppColors c = AppColors.of(context);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.62,
        child: ListView(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppDimens.s16, AppDimens.s16, AppDimens.s16, AppDimens.s4),
              child: Text('常见题库网站',
                  style:
                      AppTypography.panelTitle.copyWith(color: c.textPrimary)),
            ),
            _groupHeader(context, '能直接接入（站内复制配置 → 导入 JSON）'),
            for (final BankSite s in kBankSites)
              if (s.kind == BankSiteKind.jsonConfig)
                _siteTile(context, s,
                    onTemplate: s.template == null
                        ? null
                        : () => _useTemplate(context, s)),
            _groupHeader(context, '支持同一契约，但要手填地址与令牌'),
            for (final BankSite s in kBankSites)
              if (s.kind == BankSiteKind.manualConfig) _siteTile(context, s),
            _groupHeader(context, '网页查题（复制题干人工核对）'),
            for (final BankSite s in kBankSites)
              if (s.kind == BankSiteKind.webSearch) _siteTile(context, s),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppDimens.s16, AppDimens.s4, AppDimens.s16, AppDimens.s16),
              child: Text(
                '第一组能在站内复制整份 answererWrapper 配置，回本页「添加题库」旁的'
                '导入入口粘贴即可；第二组只给契约、不给配置，地址与令牌要自己填；'
                '第三组没有接口，只能人工搜。',
                style: AppTypography.meta
                    .copyWith(color: c.textFaint, height: 1.4),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _groupHeader(BuildContext context, String text) {
    final AppColors c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppDimens.s16, AppDimens.s12, AppDimens.s16, AppDimens.s4),
      child: Text(text, style: AppTypography.meta.copyWith(color: c.textFaint)),
    );
  }

  Widget _siteTile(BuildContext context, BankSite s, {VoidCallback? onTemplate}) {
    return ListTile(
      key: ValueKey<String>('bank-site-${s.name}'),
      dense: true,
      title: Text(s.name),
      subtitle: Text(s.note, style: AppTypography.meta),
      isThreeLine: true,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (onTemplate != null)
            TextButton(
              key: ValueKey<String>('bank-site-template-${s.name}'),
              onPressed: onTemplate,
              child: const Text('模板'),
            ),
          TextButton(
            key: ValueKey<String>('bank-site-open-${s.name}'),
            onPressed: () => _openSite(context, s.url),
            child: const Text('打开'),
          ),
        ],
      ),
    );
  }

  /// 用站点公开契约预填一份配置：地址、方法、请求体、字段路径都填好，
  /// 只留令牌要用户自己粘——令牌永远不预置、不写进代码。
  Future<void> _useTemplate(BuildContext sheetContext, BankSite s) async {
    Navigator.of(sheetContext).pop();
    await showAnswerBankEditor(
      page,
      profile: profileFromTemplate(s, model.newId()),
      asNew: true,
      hint: s.template?.hint ?? '',
    );
  }

  Future<void> _openSite(BuildContext context, String url) async {
    final bool ok = await SystemIntents.openUrl(url);
    if (ok || !context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('打不开浏览器。地址是 $url')));
  }
}
