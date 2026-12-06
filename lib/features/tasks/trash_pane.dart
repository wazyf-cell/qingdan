import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/application/task_use_case.dart';
import 'package:qingdan/domain/task.dart';
import 'package:qingdan/features/settings/settings_model.dart';
import 'package:qingdan/features/shell/sidebar/sidebar_model.dart';
import 'package:qingdan/features/shell/sidebar/sync_status_model.dart';
import 'package:qingdan/features/tasks/task_pane_model.dart';
import 'package:qingdan/features/tasks/task_row.dart';
import 'package:qingdan/features/tasks/trash_error_view.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

/// 回收站（F4，§2.5）：顶部「清空回收站」+ 真实的自动清空阈值提示（M6-A4），
/// 行复用 TaskRow（restoreMode），恢复 / 彻底删除，彻底删除需确认。
class TrashPane extends StatefulWidget {
  const TrashPane({super.key});

  @override
  State<TrashPane> createState() => _TrashPaneState();
}

class _TrashPaneState extends State<TrashPane> {
  List<Task> _trashed = <Task>[];
  bool _loaded = false;

  /// 读/写失败时的提示。非 null 就显示「重试」，不把失败画成「回收站是空的」
  /// ——空态和读不到是两件事，混在一起会让人以为数据没了。
  String? _error;

  SyncStatusModel? _sync;
  DateTime? _lastSyncSeen;

  TaskUseCase? get _useCase => context.read<TaskPaneModel>().useCase;

  /// 阈值文案读自 [SettingsModel]（watch：设置里改档立刻刷新此处）。
  /// `maybeWatch` 兜底默认 30 天：provider 树缺 SettingsModel 的老测试壳不炸，
  /// 且兜底值与旧写死文案语义一致。括号里那句必须留着——无后台真定时，
  /// 清空只发生在「启动时 + 应用存活期每 30 分钟」的检查里，须如实告知。
  String _purgeHint(BuildContext context) {
    final int days = Provider.of<SettingsModel?>(context)?.trashPurgeDays ??
        SettingsModel.kTrashPurgeDaysDefault;
    return days <= 0 ? '不会自动清除' : '$days 天后自动清除（应用打开时检查）';
  }

  @override
  void initState() {
    super.initState();
    _reload();
    // 本面板随页签销毁重建，只靠 initState 那一次读库，别的设备删/恢复的任务
    // 要等重启才出现。照 `course_pane.dart` 的 `_onSyncChanged` 接一次：
    // 同步轮次变了就重读。未装配同步层（纯 UI 测试）时照常工作。
    final SyncStatusModel? sync = context.read<SyncStatusModel?>();
    if (sync != null) {
      _sync = sync;
      _lastSyncSeen = sync.status.lastSuccessAt;
      sync.addListener(_onSyncChanged);
    }
  }

  @override
  void dispose() {
    _sync?.removeListener(_onSyncChanged);
    super.dispose();
  }

  void _onSyncChanged() {
    final DateTime? now = _sync?.status.lastSuccessAt;
    if (now == null || now == _lastSyncSeen) return;
    _lastSyncSeen = now;
    if (!mounted) return;
    _reload();
  }

  Future<void> _reload() async {
    try {
      final List<Task> trashed = await _useCase?.findTrashed() ?? <Task>[];
      if (!mounted) return;
      setState(() {
        _trashed = trashed;
        _error = null;
        _loaded = true;
      });
    } on Object catch (e) {
      debugPrint('回收站读取失败：$e');
      if (!mounted) return;
      setState(() {
        _error = '回收站读取失败';
        _loaded = true;
      });
    }
  }

  /// 写操作统一出口：失败换成可重试的提示，不向 Zone 抛。
  Future<bool> _run(Future<void> Function() action, String failure) async {
    try {
      await action();
      _failedAction = null;
      return true;
    } on Object catch (e) {
      debugPrint('$failure：$e');
      _failedAction = action;
      if (mounted) setState(() => _error = failure);
      return false;
    }
  }

  /// 上次失败的写操作（「重试」按钮重跑它，而不是只把列表重读一遍——
  /// 只重读会显示「列表回来了」，但那件事其实还是没做）。
  Future<void> Function()? _failedAction;

  Future<void> _retry() async {
    final Future<void> Function()? action = _failedAction;
    if (action == null) {
      await _reload();
      return;
    }
    // 失败文案沿用上一条：重试失败时不该变一句新的、让人以为是别的问题。
    final bool ok = await _run(action, _error ?? '操作失败，请重试');
    if (ok) {
      await _reload();
      return;
    }
    // 重试又失败：留在失败态，继续可重试。
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(AppDimens.listPanePaddingH,
              AppDimens.s12, AppDimens.s8, AppDimens.s8),
          child: Row(
            children: <Widget>[
              // §2.6：<720dp 时页标题归 56dp 顶栏，本工具行只留操作项，
              // 否则「回收站」会在顶栏与工具行各渲染一次。
              if (MediaQuery.sizeOf(context).width <
                  AppDimens.breakpointNarrow)
                const Spacer()
              else
                Expanded(
                  child: Text('回收站',
                      key: const ValueKey<String>('paneTitle'),
                      style: AppTypography.pageTitle),
                ),
              GestureDetector(
                onTap: _trashed.isEmpty ? null : _emptyTrash,
                child: Text('清空回收站',
                    style: TextStyle(
                        fontSize: 13,
                        color: _trashed.isEmpty
                            ? colors.textFaint
                            : colors.overdue)),
              ),
            ],
          ),
        ),
        Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: AppDimens.listPanePaddingH),
          child: Text(_purgeHint(context),
              key: const ValueKey<String>('trashPurgeHint'),
              style: TextStyle(fontSize: 12, color: colors.textFaint)),
        ),
        const SizedBox(height: AppDimens.s4),
        Expanded(child: _buildList(context)),
      ],
    );
  }

  Widget _buildList(BuildContext context) {
    if (!_loaded) return const SizedBox.expand();
    final String? error = _error;
    if (error != null) {
      return TrashErrorView(message: error, onRetry: _retry);
    }
    if (_trashed.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.delete_outline,
                size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: AppDimens.s12),
            Text('回收站是空的',
                style: TextStyle(
                    color: Theme.of(context).colorScheme.outline)),
          ],
        ),
      );
    }
    return ListView.builder(
      itemCount: _trashed.length,
      itemBuilder: (BuildContext context, int index) {
        final Task task = _trashed[index];
        return TaskRow(
          key: ValueKey<String>(task.id),
          index: index,
          task: task,
          restoreMode: true,
          onToggle: () {},
          onOpenDetail: () {},
          onDelete: () {},
          onRestore: () => _restore(task),
          onDeleteForever: () => _deleteForever(task),
          onChangePriority: (_) {},
          onEditDate: () {},
          onCopyAsText: () {},
          onMoveToList: (_) {},
        );
      },
    );
  }

  Future<void> _restore(Task task) async {
    final bool ok =
        await _run(() async => _useCase?.restore(task.id), '恢复失败，请重试');
    if (!ok || !mounted) return;
    context.read<SidebarModel>().load();
    await _reload();
  }

  Future<void> _deleteForever(Task task) async {
    final bool? confirmed = await _confirm(
      context,
      title: '彻底删除任务？',
      body: '「${task.title}」将被永久删除，此操作无法撤销。',
      actionLabel: '彻底删除',
    );
    if (confirmed != true) return;
    final bool ok = await _run(
        () async => _useCase?.deleteForever(task.id), '彻底删除失败，请重试');
    // 失败时**不**重读：`_reload()` 成功会把 `_error` 清成 null，
    // 刚写下的「彻底删除失败」一句都看不见，用户只会觉得点了没反应。
    if (!ok) return;
    await _reload();
  }

  Future<void> _emptyTrash() async {
    final bool? confirmed = await _confirm(
      context,
      title: '清空回收站？',
      body: '回收站中的全部任务将被永久删除，此操作无法撤销。',
      actionLabel: '清空回收站',
    );
    if (confirmed != true) return;
    final bool ok =
        await _run(() async => _useCase?.emptyTrash(), '清空失败，请重试');
    if (!ok) return; // 同 _deleteForever：重读会把失败提示抹掉。
    await _reload();
  }

  static Future<bool?> _confirm(
    BuildContext context, {
    required String title,
    required String body,
    required String actionLabel,
  }) {
    final AppColors colors = AppColors.of(context);
    return showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        content: Text(body, style: const TextStyle(fontSize: 14)),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
                backgroundColor: colors.overdue,
                foregroundColor: Colors.white),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}
