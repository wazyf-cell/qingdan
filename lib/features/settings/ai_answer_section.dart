/// 设置 · AI 答题节（M7.1）：多份配置、一份生效、增删改与两个测试入口。
///
/// 本节只做配置管理，不发起作答；作答发生在学习通题目页的答题入口里。
/// Key 不出现在列表（只在编辑页输入），列表只显示「协议 · 模型」与是否生效。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'ai_model_probe_sheet.dart';
import 'ai_profile_editor.dart';
import 'answer_profiles_model.dart';

const String kAiSectionAddKey = 'ai-set-add';

class AiAnswerSection extends StatelessWidget {
  const AiAnswerSection({super.key, this.showTitle = true});

  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final AnswerProfilesModel model = context.watch<AnswerProfilesModel>();
    final AiProfile? active = model.active;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showTitle) ...<Widget>[
          Text('AI 答题',
              style:
                  AppTypography.panelTitle.copyWith(color: colors.textPrimary)),
          const SizedBox(height: AppDimens.s8),
        ],
        if (model.profiles.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimens.s8),
            child: Text('还没有配置。添加一份后，作业/考试题目页的「答题」才会用它。',
                key: const ValueKey<String>('ai-set-empty'),
                style: AppTypography.meta.copyWith(color: colors.textSecondary)),
          ),
        for (final AiProfile p in model.profiles)
          _tile(context, colors, model, p, p.id == active?.id),
        ListTile(
          key: const ValueKey<String>(kAiSectionAddKey),
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: AppDimens.s4),
          leading: const Icon(Icons.add, size: 20),
          title: const Text('添加 AI 配置'),
          subtitle: Text('OpenAI / Anthropic / Gemini 三种协议',
              style: AppTypography.meta),
          onTap: () => showAiProfileEditor(context),
        ),
        Padding(
          padding: const EdgeInsets.only(top: AppDimens.s8),
          child: Text(
            '当前生效：${active?.name ?? '未选择'}。作答时按题逐个请求，图片题走视觉通道；'
            'Key 只存系统凭据库，不写入数据库、不进日志。',
            style: AppTypography.meta
                .copyWith(color: colors.textFaint, height: 1.4),
          ),
        ),
      ],
    );
  }

  Widget _tile(BuildContext context, AppColors colors, AnswerProfilesModel model,
      AiProfile p, bool active) {
    return ListTile(
      key: ValueKey<String>('ai-set-${p.id}'),
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: AppDimens.s4),
      leading: Icon(active ? Icons.check_circle : Icons.circle_outlined,
          size: 20, color: active ? colors.success : colors.textFaint),
      title: Text(p.name.isEmpty ? '未命名' : p.name),
      subtitle: Text(
          '${p.protocol.label} · ${p.model.isEmpty ? '未填模型' : p.model}',
          style: AppTypography.meta),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IconButton(
            key: ValueKey<String>('ai-set-probe-${p.id}'),
            tooltip: '测试模型',
            icon: const Icon(Icons.network_check, size: 20),
            onPressed: () => _openProbe(context, model, p),
          ),
          IconButton(
            key: ValueKey<String>('ai-set-active-${p.id}'),
            tooltip: '设为生效',
            icon: Icon(active ? Icons.check : Icons.check_box_outlined,
                size: 20),
            onPressed: active ? null : () => model.setActive(p.id),
          ),
          IconButton(
            key: ValueKey<String>('ai-set-delete-${p.id}'),
            tooltip: '删除',
            icon: const Icon(Icons.delete_outline, size: 20),
            onPressed: () => _confirmDelete(context, model, p),
          ),
        ],
      ),
      onTap: () => showAiProfileEditor(context, profile: p),
    );
  }

  Future<void> _openProbe(
      BuildContext context, AnswerProfilesModel model, AiProfile p) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext _) =>
          AiModelProbeSheet(profile: p, profiles: model),
    );
  }

  Future<void> _confirmDelete(
      BuildContext context, AnswerProfilesModel model, AiProfile p) async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('删除这份 AI 配置？'),
        content: Text('「${p.name}」及其凭据会一并删除，不可恢复。'),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消')),
          TextButton(
              key: const ValueKey<String>('ai-set-delete-confirm'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('删除')),
        ],
      ),
    );
    if (yes == true) await model.remove(p.id);
  }
}
