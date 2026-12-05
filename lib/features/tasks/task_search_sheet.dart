/// F10 搜索弹层（批 3①）：顶栏放大镜 → 关键词输入 → 结果列表 → 进详情。
///
/// 为什么是弹层而不是第四个页签或独立路由：搜索是「用完就关」的临时动作，
/// 结果不该留在列表里（会把 chip 计数、拖拽排序、键盘上下选一起搞乱）。
/// 结果行复用 `task_row_builder.dart` 的同一份接线，和列表页长得一模一样。
///
/// 只搜未删除任务的标题与备注（`TaskDao.search` 的既有语义，DAO 侧已有测试）。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:qingdan/domain/task.dart';
import 'package:qingdan/features/tasks/task_pane_model.dart';
import 'package:qingdan/features/tasks/task_row_builder.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';

/// 打开搜索弹层。桌面三栏与窄屏清单页都从这里进。
Future<void> showTaskSearch(
  BuildContext context, {
  required TaskPaneModel model,
  VoidCallback? onOpenDetailPage,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.of(context).surface,
    builder: (BuildContext _) => TaskSearchSheet(
      model: model,
      onOpenDetailPage: onOpenDetailPage,
    ),
  );
}

class TaskSearchSheet extends StatefulWidget {
  const TaskSearchSheet({
    super.key,
    required this.model,
    this.onOpenDetailPage,
  });

  final TaskPaneModel model;

  /// 窄屏形态：点结果行后由外层壳推全屏详情页。
  final VoidCallback? onOpenDetailPage;

  @override
  State<TaskSearchSheet> createState() => _TaskSearchSheetState();
}

class _TaskSearchSheetState extends State<TaskSearchSheet> {
  /// 输入防抖：每敲一个字都查库没有意义（自用规模下也不慢，但没必要）。
  static const Duration kDebounce = Duration(milliseconds: 250);

  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;

  /// 结果批次号：慢查询回来时如果用户又改了关键词，旧结果直接丢掉。
  int _seq = 0;

  List<Task> _results = const <Task>[];
  String _keyword = '';
  bool _searching = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    setState(() => _keyword = value.trim());
    if (_keyword.isEmpty) {
      _seq++; // 让在途结果作废
      setState(() {
        _results = const <Task>[];
        _searching = false;
        _error = null;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(kDebounce, () => unawaited(_run(_keyword)));
  }

  Future<void> _run(String keyword) async {
    final int seq = ++_seq;
    try {
      final List<Task> hits = await widget.model.search(keyword);
      if (!mounted || seq != _seq) return;
      setState(() {
        _results = hits;
        _searching = false;
        _error = null;
      });
    } catch (e) {
      debugPrint('搜索失败：$e');
      if (!mounted || seq != _seq) return;
      setState(() {
        _searching = false;
        _error = '搜索失败，请重试';
      });
    }
  }

  /// 点结果行：先关弹层，再开详情——否则弹层盖在详情上，看起来像没反应。
  void _open(Task task) {
    Navigator.of(context).pop();
    widget.model.openDetail(task.id);
    widget.onOpenDetailPage?.call();
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return FractionallySizedBox(
      heightFactor: 0.85,
      child: Padding(
        // 键盘弹起时把输入框顶上来。
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(AppDimens.listPanePaddingH,
                  AppDimens.s12, AppDimens.s8, AppDimens.s8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('search-field'),
                      controller: _controller,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: _onChanged,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: '搜索标题或备注',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('search-close'),
                    tooltip: '关闭搜索',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close, size: 20, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            Expanded(child: _body(colors)),
          ],
        ),
      ),
    );
  }

  Widget _body(AppColors colors) {
    if (_error != null) {
      return Center(
        child: Text(_error!, key: const ValueKey<String>('search-error')),
      );
    }
    if (_keyword.isEmpty) {
      return Center(
        child: Text(
          '输入标题或备注关键词',
          key: const ValueKey<String>('search-hint'),
          style: TextStyle(color: colors.textSecondary),
        ),
      );
    }
    if (_searching) {
      return const Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_results.isEmpty) {
      return Center(
        child: Text(
          '没有匹配的任务',
          key: const ValueKey<String>('search-empty'),
          style: TextStyle(color: colors.textSecondary),
        ),
      );
    }
    return ListView.builder(
      key: const ValueKey<String>('search-results'),
      padding: const EdgeInsets.only(bottom: AppDimens.s16),
      itemCount: _results.length,
      itemBuilder: (BuildContext context, int index) => buildTaskRow(
        context: context,
        model: widget.model,
        task: _results[index],
        index: index,
        // 搜索里没有拖拽：结果顺序不是手动排的，拖它没有意义。
        onOpenDetail: () => _open(_results[index]),
      ),
    );
  }
}
