// 排序方式的持久化（批 3②）与关键词搜索（批 3①）——从 `task_pane_model.dart`
// 搬出来，只为守住单文件 300 行红线。行为与公开语义一字未改。
part of 'task_pane_model.dart';

/// prefs 访问的一层薄封装。
///
/// 为什么要包一层而不是让模型自己 `SharedPreferences.getInstance()`：
/// 测试里注入的是 mock 实例（`setMockInitialValues` 之后的那个单例），生产里
/// 走懒加载；包一层之后「读到脏值 / 读失败」的兜底只有一处，不必在调用点重复。
class _SortModePrefs {
  _SortModePrefs(this._injected);

  final SharedPreferences? _injected;
  SharedPreferences? _resolved;

  Future<SharedPreferences> _instance() async =>
      _resolved ??= _injected ?? await SharedPreferences.getInstance();

  /// 读不到（含平台通道异常）一律返回 null，由调用方退回默认档。
  Future<String?> read() async {
    try {
      return (await _instance()).getString(TaskPaneModel.kSortModeKey);
    } catch (e) {
      debugPrint('读取排序方式失败：$e');
      return null;
    }
  }

  Future<void> write(String value) async {
    try {
      await (await _instance()).setString(TaskPaneModel.kSortModeKey, value);
    } catch (e) {
      debugPrint('保存排序方式失败：$e');
    }
  }
}

/// 排序与搜索：模型的状态在 `task_pane_model.dart`，这里只放动作。
///
/// 扩展里能读私有成员（同库），但**不能声明字段**——所以 `sortMode` 与
/// `_sortPrefs` 都留在主文件，这里只写方法。
extension TaskPaneSort on TaskPaneModel {
  /// F10 搜索：只搜未删除任务的标题与备注（`TaskDao.search` 的既有语义）。
  /// 空关键词直接返回空表，不打库。
  Future<List<Task>> search(String keyword) async {
    final TaskUseCase? useCase = _useCase;
    final String query = keyword.trim();
    if (useCase == null || query.isEmpty) return const <Task>[];
    return useCase.searchTasks(query);
  }

  /// 切排序档：立刻重排当前列表，再把选择写进 prefs。
  void setSortMode(TaskSortMode mode) {
    sortMode = mode;
    _applySort();
    _changed();
    // 批 3②：持久化是副作用，写失败不该影响这次排序（界面已经变了）。
    unawaited(_persistSortMode(mode));
  }

  /// 启动时恢复上次的选择（`main()` 里**先于**首屏 `load()` 调用：
  /// 反过来会让首帧按手动排序画一次再跳）。脏值 / 没值退回手动排序，不抛。
  Future<void> restoreSortMode() async {
    final String? raw = await _sortPrefs.read();
    final TaskSortMode mode = TaskSortMode.values.firstWhere(
      (TaskSortMode m) => m.name == raw,
      orElse: () => TaskSortMode.manual,
    );
    if (mode == sortMode) return;
    sortMode = mode;
    _applySort();
    _changed();
  }

  /// 按当前档重排已加载的列表。智能视图恒按日期（`load()` 的 switch 根本不看
  /// `sortMode`），这里跳过它们——否则会把「今天」的分组顺序打乱。
  void _applySort() {
    if (!isUserList || tasks.isEmpty) return;
    tasks = sortTasks(tasks, sortMode, smart: false);
  }

  Future<void> _persistSortMode(TaskSortMode mode) =>
      _sortPrefs.write(mode.name);
}
