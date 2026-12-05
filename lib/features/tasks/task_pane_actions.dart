part of 'task_pane_model.dart';

/// 任务写操作：全部经用例层（UI 不碰 DAO），完成后刷侧栏计数并重载列表。
///
/// 单独成 part 只为守住单文件 300 行；`_refreshSidebar` 留在主文件里
/// （构造函数与 `createQuickAdd` 都要用），扩展内经 `this` 直接调用。
///
/// 每个动作都包在 `_guard` 里（批 1③）：失败不再变成 Zone 里的未捕获异常，
/// 而是留一条 `actionError`，由列表页换成顶部回执。
extension TaskPaneActions on TaskPaneModel {
  Future<void> toggleComplete(Task task) => _guard(() async {
        final TaskUseCase? useCase = _useCase;
        if (useCase == null) return;
        final bool completing = !task.completed;
        await useCase.setCompleted(task, completing);
        _refreshSidebar();
        if (completing && collapsesCompleted) {
          _scheduleCollapse(task.id);
        } else {
          await load();
        }
      });

  /// §3.1：2s 后 200ms 高度塌缩移除（行保持原位不沉底）。
  void _scheduleCollapse(String taskId) {
    _collapseTimer?.cancel();
    _collapseTimer = Timer(const Duration(seconds: 2), () {
      collapsing.add(taskId);
      _changed();
      Timer(const Duration(milliseconds: 200), () {
        collapsing.remove(taskId);
        tasks.removeWhere((Task t) => t.id == taskId);
        _changed();
      });
    });
  }

  /// 删除（→回收站，§3.6 不确认）。返回标题供 SnackBar；撤销用 [undoDelete]。
  /// 返回 null = 这次没删成——调用方不能说「已删除」。
  Future<String?> deleteTask(Task task) async {
    final bool ok = await _guard(() async {
      final TaskUseCase? useCase = _useCase;
      if (useCase == null) return;
      await useCase.moveToTrash(task.id);
      if (detailTaskId == task.id) closeDetail();
      _refreshSidebar();
      await load();
    });
    return ok ? task.title : null;
  }

  Future<void> undoDelete(String taskId) => _guard(() async {
        await _useCase?.restore(taskId);
        _refreshSidebar();
        await load();
      });

  /// 手动拖拽排序结果落库（F9）。
  /// 注意：ReorderableListView.onReorderItem 的 newIndex 已自动调整，
  /// 这里不能再 `newIndex > oldIndex` 时减一（否则双重调整）。
  Future<void> reorderManual(int oldIndex, int newIndex) => _guard(() async {
        final TaskUseCase? useCase = _useCase;
        if (useCase == null ||
            !isUserList ||
            sortMode != TaskSortMode.manual) {
          return;
        }
        final Task moved = tasks.removeAt(oldIndex);
        tasks.insert(newIndex, moved);
        _changed();
        await useCase.reorder(tasks);
        _refreshSidebar();
      });
}
