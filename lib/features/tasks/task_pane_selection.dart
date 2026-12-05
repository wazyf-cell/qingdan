// 选中 / 详情开关——从 `task_pane_model.dart` 搬出来，只为守住 300 行红线。
// 状态字段（selectedTaskId / detailTaskId / detailTask / detailPageRequest）
// 扩展里声明不了，仍留在主文件；这里只有动作。
part of 'task_pane_model.dart';

extension TaskPaneSelection on TaskPaneModel {
  void selectTask(String? id) {
    selectedTaskId = id;
    _changed();
  }

  void moveSelection(int delta) {
    if (tasks.isEmpty) return;
    int index = tasks.indexWhere((Task t) => t.id == selectedTaskId);
    if (index < 0) {
      index = delta > 0 ? -1 : 0;
    }
    index = (index + delta).clamp(0, tasks.length - 1);
    selectTask(tasks[index].id);
  }

  void openDetail([String? taskId]) {
    detailTaskId = taskId ??
        selectedTaskId ??
        (tasks.isNotEmpty ? tasks.first.id : null);
    // 换了一条任务：上一轮的兜底快照必须作废，否则会把旧任务渲染出来。
    detailTask = null;
    if (detailTaskId != null) selectTask(detailTaskId);
    _changed();
    final String? id = detailTaskId;
    if (id != null) unawaited(_fillDetailSnapshot(id));
  }

  /// 当前视图过滤掉了这条任务时，补一条兜底快照。
  ///
  /// 真机验收抓到的缺陷（2026-12-06）：从搜索结果点进来，任务多半**不在**当前
  /// 视图里（搜「交开题」时列表停在「今天」，而它没有到期日）。`load()` 里那条
  /// 快照只在刷新时填，`openDetail` 之后没有刷新，于是详情页整块空态——
  /// 点了结果看起来像没反应。这里按需补读一次；列表里有的就不读。
  Future<void> _fillDetailSnapshot(String id) async {
    if (tasks.any((Task t) => t.id == id)) return;
    final Task? found = await _useCase?.findById(id);
    // 期间用户换了任务或关了详情：这次结果作废（否则会把 A 渲染到 B 的位置）。
    if (detailTaskId != id) return;
    detailTask = found;
    _changed();
  }

  void closeDetail() {
    detailTaskId = null;
    detailTask = null;
    _changed();
  }

  /// 点通知进来：选中并打开该任务，另请壳推全屏详情页（窄屏详情不是内嵌面板）。
  void openDetailFromNotification(String taskId) {
    // 顺序不能反：`openDetail` 自己就通知了，计数要是加在后面，
    // 壳在那次回调里看到的仍是旧值 → 永远不推页（第一版就是这么测出来的）。
    detailPageRequest++;
    openDetail(taskId);
  }

  void focusQuickAdd() => quickAddFocus.requestFocus();
}
