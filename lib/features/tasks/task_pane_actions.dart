part of 'task_pane_model.dart';

/// 任务写操作：全部经用例层（UI 不碰 DAO），完成后刷侧栏计数并重载列表。
///
/// 单独成 part 只为守住单文件 300 行；`_refreshSidebar` 留在主文件里
/// （构造函数与 `createQuickAdd` 都要用），扩展内经 `this` 直接调用。
extension TaskPaneActions on TaskPaneModel {
  Future<void> toggleComplete(Task task) async {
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
  }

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
  Future<String> deleteTask(Task task) async {
    final TaskUseCase? useCase = _useCase;
    if (useCase == null) return task.title;
    await useCase.moveToTrash(task.id);
    if (detailTaskId == task.id) closeDetail();
    _refreshSidebar();
    await load();
    return task.title;
  }

  Future<void> undoDelete(String taskId) async {
    await _useCase?.restore(taskId);
    _refreshSidebar();
    await load();
  }

  /// 手动拖拽排序结果落库（F9）。
  /// 注意：ReorderableListView.onReorderItem 的 newIndex 已自动调整，
  /// 这里不能再 `newIndex > oldIndex` 时减一（否则双重调整）。
  Future<void> reorderManual(int oldIndex, int newIndex) async {
    final TaskUseCase? useCase = _useCase;
    if (useCase == null || !isUserList || sortMode != TaskSortMode.manual) {
      return;
    }
    final Task moved = tasks.removeAt(oldIndex);
    tasks.insert(newIndex, moved);
    _changed();
    await useCase.reorder(tasks);
    _refreshSidebar();
  }
}
