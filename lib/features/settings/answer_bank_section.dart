/// 设置 · 题库答题节（M7.2）：多份题库配置、一份生效、AI 兜底开关。
///
/// 题库是「脚本源」的答案来源：按题现查，命中率靠题干匹配，不会把整卷一次性
/// 发给第三方。本节只管配置，不发起作答。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/domain/answer_bank.dart';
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
            '当前生效：${active?.name ?? '未选择'}。题库按题现查、不缓存答案；'
            '令牌只存系统凭据库。',
            style: AppTypography.meta
                .copyWith(color: colors.textFaint, height: 1.4),
          ),
        ),
      ],
    );
  }

  Widget _tile(BuildContext context, AppColors colors, AnswerBankModel model,
      AnswerBankProfile p, bool active) {
    return ListTile(
      key: ValueKey<String>('bank-set-${p.id}'),
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: AppDimens.s4),
      leading: Icon(active ? Icons.check_circle : Icons.circle_outlined,
          size: 20, color: active ? colors.success : colors.textFaint),
      title: Text(p.name.isEmpty ? '未命名' : p.name),
      subtitle: Text(
          '${p.method} · ${p.enabled ? '启用' : '已停用'} · ${p.url}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.meta),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            key: ValueKey<String>('bank-set-active-${p.id}'),
            tooltip: '设为生效',
            icon: Icon(active ? Icons.check : Icons.check_box_outlined,
                size: 20),
            onPressed: active ? null : () => model.setActive(p.id),
          ),
          IconButton(
            key: ValueKey<String>('bank-set-delete-${p.id}'),
            tooltip: '删除',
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
