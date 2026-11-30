/// 设置 · 题库答题节（M7.2）：多份题库配置、一份生效、AI 兜底开关。
///
/// 题库是「脚本源」的答案来源：按题现查，命中率靠题干匹配，不会把整卷一次性
/// 发给第三方。本节只管配置，不发起作答。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_bank_presets.dart';
import 'package:qingdan/platform/system_intents.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'answer_bank_editor.dart';
import 'answer_bank_model.dart';

const String kBankSectionAddKey = 'bank-set-add';

class AnswerBankSection extends StatelessWidget {
  const AnswerBankSection({super.key, this.showTitle = true});

  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final AnswerBankModel model = context.watch<AnswerBankModel>();
    final AnswerBankProfile? active = model.active;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showTitle) ...<Widget>[
          Text('题库答题',
              style:
                  AppTypography.panelTitle.copyWith(color: colors.textPrimary)),
          const SizedBox(height: AppDimens.s8),
        ],
        if (model.banks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimens.s8),
            child: Text(
                '还没有题库。添加一份后，答题时先查题库，查不到再交给 AI。',
                key: const ValueKey<String>('bank-set-empty'),
                style: AppTypography.meta.copyWith(color: colors.textSecondary)),
          ),
        for (final AnswerBankProfile p in model.banks)
          _tile(context, colors, model, p, p.id == active?.id),
        ListTile(
          key: const ValueKey<String>('bank-set-sites'),
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: AppDimens.s4),
          leading: const Icon(Icons.public, size: 20),
          title: const Text('常见题库网站'),
          subtitle: Text(
              '${kBankSites.length} 站：能导入 JSON 的直接接入，其余网页查题',
              style: AppTypography.meta),
          trailing: const Icon(Icons.chevron_right, size: 20),
          onTap: () => _showSites(context),
        ),
        ListTile(
          key: const ValueKey<String>(kBankSectionAddKey),
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: AppDimens.s4),
          leading: const Icon(Icons.add, size: 20),
          title: const Text('添加题库'),
          subtitle: Text('标准 answererWrapper 契约，支持粘贴 JSON 导入',
              style: AppTypography.meta),
          onTap: () => showAnswerBankEditor(context),
        ),
        SwitchListTile(
          key: const ValueKey<String>('bank-fallback'),
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: AppDimens.s4),
          value: model.aiFallback,
          onChanged: (bool v) => model.setAiFallback(v),
          title: const Text('题库查不到时交给 AI'),
          subtitle: Text('关掉就只用题库：查不到直接记失败，不发模型请求',
              style: AppTypography.meta),
        ),
        Padding(
          padding: const EdgeInsets.only(top: AppDimens.s8),
          child: Text(
            '查题顺序：${_chainHint(model)}。多份启用会依次查，第一份命中就用；'
            '只想用一份，把其余关掉即可。题库按题现查、不缓存答案；'
            '令牌只存系统凭据库。',
            key: const ValueKey<String>('bank-set-hint'),
            style: AppTypography.meta
                .copyWith(color: colors.textFaint, height: 1.4),
          ),
        ),
      ],
    );
  }

  /// 顺序说明：优先的那份在前，其余按列表顺序；一份都没启用就说清楚。
  static String _chainHint(AnswerBankModel model) {
    final List<AnswerBankProfile> chain = model.queryables;
    if (chain.isEmpty) return '没有启用的题库';
    return chain
        .map((AnswerBankProfile p) => p.name.trim().isEmpty ? '未命名' : p.name.trim())
        .join(' → ');
  }

  Future<void> _showSites(BuildContext context) {
    // Provider 在本页的上面，弹层是新的路由、读不到它：这里先把 model 取出来，
    // 再把「本页的 context」一并交给模板按钮用，别在弹层里 context.read。
    final AnswerBankModel model = context.read<AnswerBankModel>();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext ctx) {
        final AppColors c = AppColors.of(ctx);
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.62,
            child: ListView(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      AppDimens.s16, AppDimens.s16, AppDimens.s16, AppDimens.s4),
                  child: Text('常见题库网站',
                      style: AppTypography.panelTitle
                          .copyWith(color: c.textPrimary)),
                ),
                _groupHeader(ctx, '能直接接入（站内复制配置 → 导入 JSON）'),
                for (final BankSite s in kBankSites)
                  if (s.kind == BankSiteKind.jsonConfig)
                    _siteTile(ctx, s,
                        onTemplate: s.template == null
                            ? null
                            : () => _useTemplate(context, model, ctx, s)),
                _groupHeader(ctx, '支持同一契约，但要手填地址与令牌'),
                for (final BankSite s in kBankSites)
                  if (s.kind == BankSiteKind.manualConfig) _siteTile(ctx, s),
                _groupHeader(ctx, '网页查题（复制题干人工核对）'),
                for (final BankSite s in kBankSites)
                  if (s.kind == BankSiteKind.webSearch) _siteTile(ctx, s),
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
      },
    );
  }

  Widget _groupHeader(BuildContext context, String text) {
    final AppColors c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppDimens.s16, AppDimens.s12, AppDimens.s16, AppDimens.s4),
      child: Text(text,
          style: AppTypography.meta.copyWith(color: c.textFaint)),
    );
  }

  Widget _siteTile(BuildContext context, BankSite s,
      {VoidCallback? onTemplate}) {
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
  Future<void> _useTemplate(BuildContext pageContext, AnswerBankModel model,
      BuildContext sheetContext, BankSite s) async {
    Navigator.of(sheetContext).pop();
    await showAnswerBankEditor(
      pageContext,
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

  Widget _tile(BuildContext context, AppColors colors, AnswerBankModel model,
      AnswerBankProfile p, bool active) {
    // 停用的那份既不算「优先」也不算「启用」：它是被排除在查询链外的配置，
    // 只保留星标按钮让人随时把它设回优先。
    final String state =
        !p.enabled ? '已停用' : (active ? '优先' : '启用');
    final bool on = p.enabled && active;
    return ListTile(
      key: ValueKey<String>('bank-set-${p.id}'),
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: AppDimens.s4),
      leading: Icon(on ? Icons.check_circle : Icons.circle_outlined,
          size: 20, color: on ? colors.success : colors.textFaint),
      title: Text(p.name.isEmpty ? '未命名' : p.name),
      subtitle: Text(
          '${p.method} · $state · ${p.url}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.meta),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            key: ValueKey<String>('bank-set-active-${p.id}'),
            tooltip: '设为优先',
            visualDensity: VisualDensity.compact,
            icon: Icon(active ? Icons.star : Icons.star_border, size: 20),
            onPressed: active ? null : () => model.setActive(p.id),
          ),
          Switch(
            key: ValueKey<String>('bank-set-enabled-${p.id}'),
            value: p.enabled,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: (bool v) => model.setEnabled(p, v),
          ),
          IconButton(
            key: ValueKey<String>('bank-set-delete-${p.id}'),
            tooltip: '删除',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.delete_outline, size: 20),
            onPressed: () => _confirmDelete(context, model, p),
          ),
        ],
      ),
      onTap: () => showAnswerBankEditor(context, profile: p),
    );
  }

  Future<void> _confirmDelete(
      BuildContext context, AnswerBankModel model, AnswerBankProfile p) async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('删除这份题库？'),
        content: Text('「${p.name}」及其令牌会一并删除，不可恢复。'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消')),
          TextButton(
              key: const ValueKey<String>('bank-set-delete-confirm'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('删除')),
        ],
      ),
    );
    if (yes == true) await model.remove(p.id);
  }
}
