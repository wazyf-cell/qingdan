/// 设置 · 题库答题节（M7.2）：多份题库配置、一份生效、AI 兜底开关。
///
/// 题库是「脚本源」的答案来源：按题现查，命中率靠题干匹配，不会把整卷一次性
/// 发给第三方。本节只管配置，不发起作答。站点弹层在 `answer_bank_sites_sheet.dart`。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_bank_chain.dart';
import 'package:qingdan/domain/answer_bank_presets.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'answer_bank_editor.dart';
import 'answer_bank_model.dart';
import 'answer_bank_sites_sheet.dart';
import 'answer_mode_picker.dart';

const String kBankSectionAddKey = 'bank-set-add';

/// 免费档就能用的三家：一键补齐，省去逐个点「模板」。
const Set<String> _kFreeSiteNames = <String>{
  'OCS 题库（ICodeF）',
  '万能题库',
  '爱点题库',
};

class AnswerBankSection extends StatelessWidget {
  const AnswerBankSection({super.key, this.showTitle = true});

  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final AnswerBankModel model = context.watch<AnswerBankModel>();
    final AnswerBankProfile? active = model.active;
    final List<BankSite> free = _missingFree(model);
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
                '还没有题库。要用题库作答就添加一份；只选「仅 AI」可以不加。',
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
          onTap: () => showBankSitesSheet(context),
        ),
        if (free.isNotEmpty)
          ListTile(
            key: const ValueKey<String>('bank-set-import-free'),
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: AppDimens.s4),
            leading: const Icon(Icons.download_done, size: 20),
            title: Text('一键添加免费题库（${free.length} 份）'),
            subtitle: Text('${free.map((BankSite s) => s.name).join('、')}；令牌在各自编辑页补',
                style: AppTypography.meta),
            onTap: () => _importFree(context, model, free),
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
        AnswerModePicker(mode: model.mode, onChanged: model.setMode),
        _ChainPreview(model: model),
      ],
    );
  }

  /// 还没加的那几家免费题库（URL 已在列表里就算加过了）。
  static List<BankSite> _missingFree(AnswerBankModel model) {
    final Set<String> urls = <String>{
      for (final AnswerBankProfile p in model.banks) p.url.trim(),
    };
    return <BankSite>[
      for (final BankSite s in kApiSites)
        if (_kFreeSiteNames.contains(s.name) &&
            s.template != null &&
            !urls.contains(s.template!.apiUrl))
          s,
    ];
  }

  Future<void> _importFree(
      BuildContext context, AnswerBankModel model, List<BankSite> sites) async {
    for (final BankSite s in sites) {
      await model.upsert(profileFromTemplate(s, model.newId()));
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('已添加 ${sites.length} 份免费题库；令牌可在各自编辑页补，'
            '也可以先不加令牌试连通')));
  }

  Widget _tile(BuildContext context, AppColors colors, AnswerBankModel model,
      AnswerBankProfile p, bool active) {
    // 停用的那份既不算「优先」也不算「启用」：它是被排除在查询链外的配置，
    // 只保留星标按钮让人随时把它设回优先。
    final String state = !p.enabled ? '已停用' : (active ? '优先' : '启用');
    final bool on = p.enabled && active;
    final BankLinkState? last = model.lastStateOf(p.id);
    return ListTile(
      key: ValueKey<String>('bank-set-${p.id}'),
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: AppDimens.s4),
      leading: Icon(on ? Icons.check_circle : Icons.circle_outlined,
          size: 20, color: on ? colors.success : colors.textFaint),
      title: Text(p.name.isEmpty ? '未命名' : p.name),
      subtitle: Row(
        children: <Widget>[
          if (last != null) ...<Widget>[
            _StatusDot(state: last, colors: colors, id: p.id),
            const SizedBox(width: AppDimens.s4),
          ],
          Expanded(
            child: Text('${p.method} · $state · ${p.url}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.meta),
          ),
        ],
      ),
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
          // 上下移与删除收进溢出菜单：窄屏上四个按钮会把标题挤没。
          PopupMenuButton<String>(
            key: ValueKey<String>('bank-set-menu-${p.id}'),
            tooltip: '更多',
            onSelected: (String action) {
              switch (action) {
                case 'up':
                  model.reorder(p.id, -1);
                  break;
                case 'down':
                  model.reorder(p.id, 1);
                  break;
                case 'delete':
                  _confirmDelete(context, model, p);
                  break;
              }
            },
            itemBuilder: (BuildContext _) => <PopupMenuEntry<String>>[
              PopupMenuItem<String>(
                key: ValueKey<String>('bank-set-up-${p.id}'),
                value: 'up',
                child: const Text('上移（先查）'),
              ),
              PopupMenuItem<String>(
                key: ValueKey<String>('bank-set-down-${p.id}'),
                value: 'down',
                child: const Text('下移（后查）'),
              ),
              PopupMenuItem<String>(
                key: ValueKey<String>('bank-set-delete-${p.id}'),
                value: 'delete',
                child: const Text('删除'),
              ),
            ],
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

/// 最近一次查题的每库状态点：纯内存，重启后不显示。
class _StatusDot extends StatelessWidget {
  const _StatusDot(
      {required this.state, required this.colors, required this.id});

  final BankLinkState state;
  final AppColors colors;
  final String id;

  @override
  Widget build(BuildContext context) {
    final (Color color, String label) = switch (state) {
      BankLinkState.hit => (colors.success, '命中'),
      BankLinkState.empty => (colors.textFaint, '未收录'),
      BankLinkState.timeout => (colors.priorityMedium, '超时'),
      BankLinkState.error => (colors.overdue, '报错'),
      BankLinkState.skipped => (colors.divider, '未查'),
    };
    return Tooltip(
      message: '上次：$label',
      child: Container(
        key: ValueKey<String>('bank-set-status-$id'),
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

/// 查询顺序预览：优先的那份在前，其余按 order；一份都没启用就说清楚。
class _ChainPreview extends StatelessWidget {
  const _ChainPreview({required this.model});

  final AnswerBankModel model;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final List<AnswerBankProfile> chain = model.queryables;
    final String names = chain.isEmpty
        ? '没有启用的题库'
        : chain
            .map((AnswerBankProfile p) =>
                p.name.trim().isEmpty ? '未命名' : p.name.trim())
            .join(' → ');
    return Padding(
      padding: const EdgeInsets.only(top: AppDimens.s8),
      child: Text(
        '查题顺序：$names。前 3 个并行查、命中即停；只想用一份就把其余关掉。'
        '题库按题现查、不缓存答案；令牌只存系统凭据库。',
        key: const ValueKey<String>('bank-set-hint'),
        style: AppTypography.meta.copyWith(color: colors.textFaint, height: 1.4),
      ),
    );
  }
}
