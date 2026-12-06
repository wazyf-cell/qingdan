// ignore_for_file: prefer_initializing_formals — 命名参数不能以 _ 开头
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show FocusNode;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/application/task_use_case.dart';
import 'package:qingdan/domain/task.dart';
import 'package:qingdan/domain/task_clearing.dart';
import 'package:qingdan/domain/task_list.dart';
import 'package:qingdan/domain/task_priority.dart';
import 'package:qingdan/features/shell/sidebar/sidebar_model.dart';

import 'task_pane_queries.dart';
import 'task_view_query.dart';

// 排序四档与视图判定搬到 `task_pane_queries.dart`（300 行红线，按职责拆）。
// 这里 re-export 枚举：`tasks_page / task_list_pane / tasks_bar / detail_attributes
// / trash_pane` 与多个测试都是 `import 'task_pane_model.dart'` 拿到 TaskSortMode 的，
// 搬家不能改它们的 import，公开 API 也就一个没动。
export 'task_pane_queries.dart' show TaskSortMode;

// 写操作（完成 / 删除 / 撤销 / 拖拽排序）搬到 `task_pane_actions.dart`。
part 'task_pane_actions.dart';

// 排序方式的持久化与关键词搜索搬到 `task_pane_sort.dart`（300 行红线）。
part 'task_pane_sort.dart';

// 选中 / 详情开关搬到 `task_pane_selection.dart`（同上）。
part 'task_pane_selection.dart';

/// 任务列表状态：当前视图的任务集合、排序、选中、快捷操作。
///
/// 视图 id 跟随 [SidebarModel.selectedId]（侧栏点击切列表）。
/// [useCase] 为空时（widget 冒烟测试）load 直接返回空态。
class TaskPaneModel extends ChangeNotifier {
  TaskPaneModel({
    TaskUseCase? useCase,
    required SidebarModel sidebar,
    DateTime Function()? clock,
    SharedPreferences? prefs,
  })  : _useCase = useCase,
        _sidebar = sidebar,
        _clock = clock ?? DateTime.now,
        _sortPrefs = _SortModePrefs(prefs) {
    _lastViewId = sidebar.selectedId;
    _sidebar.addListener(_onViewChanged);
  }

  /// 上一次真正处理过的视图 id。侧栏通知有两种：**用户切了视图**与
  /// **只是计数/清单名变了**（写操作后 `sidebar.load()`）。后者不该清空选中与详情。
  String? _lastViewId;

  final TaskUseCase? _useCase;
  final SidebarModel _sidebar;
  final DateTime Function() _clock;

  /// 排序方式的持久化（批 3②，实现在 `task_pane_sort.dart`）。
  final _SortModePrefs _sortPrefs;

  DateTime get now => _clock();

  /// 详情面板编辑用（UI 只经用例层，不碰 DAO）。
  TaskUseCase? get useCase => _useCase;

  String get viewId => _sidebar.selectedId;

  /// 当前视图按当前排序排好的任务。
  List<Task> tasks = <Task>[];

  /// 用户清单缓存（详情清单下拉 / 右键移动到清单）。
  List<TaskList> lists = const <TaskList>[];

  /// 排序模式的 prefs 键（批 3②，读写实现在 `task_pane_sort.dart`）。
  static const String kSortModeKey = 'tasks.sortMode';

  /// 排序模式（F9；智能清单固定按日期，不提供手动排序，见设计 §4）。
  TaskSortMode sortMode = TaskSortMode.manual;

  /// 键盘选中行（Space 完成 / Delete 删除 / Enter 开详情 / ↑↓ 移动）。
  String? selectedTaskId;

  /// 详情面板当前展示的任务 id（Enter 打开 / Esc 关闭）。
  String? detailTaskId;

  /// 最近一次读写失败的用户提示（一次性，界面取走后清空）。
  ///
  /// 为什么不直接抛给调用方：这些动作都从 `onTap` 里 fire-and-forget 发出，
  /// 抛出去只会变成 Zone 里的未捕获异常（控制台一行栈），用户看到的是
  /// 「点了没反应」。留一条文案，由列表页换成顶部回执。
  String? actionError;

  void clearActionError() => actionError = null;

  /// 给模型外部的写路径（详情页 `_update` 之类）留一条可见提示。
  ///
  /// 详情页不能直接改 `actionError`：改完还得 `notifyListeners`，而那是
  /// protected 成员。所以由模型开一个口子，一并做掉。
  void reportActionError(String message) {
    actionError = message;
    notifyListeners();
  }

  /// 详情面板的兜底快照：`detailTaskId` 指向的任务被**当前视图过滤掉**时
  /// （最典型：在「今天」里把到期日清空，它立刻不再属于「今天」），列表里
  /// 就找不到它，面板会变成空态——用户正编辑的东西凭空消失。
  /// 这时用这条快照继续渲染。正常情况为 null：列表里有就以列表为准，
  /// 不留两份数据互相打架。
  Task? detailTask;

  /// 子任务进度（task id → [完成数, 总数]），行内 ◐n/m。
  Map<String, List<int>> subtaskProgress = <String, List<int>>{};

  /// 标签数（task id → 数量），行内标签计数。
  Map<String, int> tagCounts = <String, int>{};

  /// 智能清单中已勾完成、正在等待 2s 塌缩移除的行。
  final Set<String> collapsing = <String>{};

  /// 快速添加聚焦（Ctrl+N）。
  FocusNode quickAddFocus = FocusNode(debugLabel: 'quickAdd');

  Timer? _collapseTimer;

  bool get isUserList => isUserListView(viewId);

  /// 智能清单 / 回收站视图（快速添加落点为收集箱，listId = null）。
  bool get isSmartView => !isUserList;

  /// 当前视图名（快速添加反馈行「→ 将创建到「…」」用）。
  String get currentViewName => viewDisplayName(viewId, lists);

  /// 快速添加保存（F1）：写库 + 刷新列表与侧栏计数。
  ///
  /// 顶部输入框与右下角「＋」的快捷抽屉**共用这一条写路径**（两者只是入口不同：
  /// 前者一行文本 + 自然语言日期，后者能显式选日期 / 优先级 / 清单）。
  Future<void> createQuickAdd({
    required String title,
    String? listId,
    DateTime? dueDate,
    DateTime? startDate,
    DateTime? endDate,
    TaskPriority priority = TaskPriority.none,
  }) =>
      _guard(() async {
        final TaskUseCase? useCase = _useCase;
        if (useCase == null) return;
        await useCase.create(
            title: title,
            listId: listId,
            dueDate: dueDate,
            startDate: startDate,
            endDate: endDate,
            priority: priority);
        _refreshSidebar();
        await load();
      });

  /// 右键「移动到清单」。
  Future<void> moveToList(Task task, String? listId) => _guard(() async {
        await _useCase?.update(task.copyWith(listId: listId));
        _refreshSidebar();
        await load();
      });

  /// 右键「切换优先级」。
  Future<void> setPriority(Task task, TaskPriority priority) => _guard(() async {
        await _useCase?.update(task.copyWith(priority: priority));
        await load();
      });

  /// 右键「编辑日期」。**不限未来**：选择器 `date_time_pick.dart` 的 `firstDate`
  /// 是两年前（:14），选到过去完全允许——原括注「仅支持改到未来某天」已过期于
  /// M6-A §A3 换成 `pickDateWithOptionalTime` 那一批。[dueLocal] 为 null =
  /// 清空到期（批 1② 开放，走 [TaskUseCase.clearField]）。
  Future<void> setDueDate(Task task, DateTime? dueLocal) => _guard(() async {
        if (dueLocal == null) {
          await _useCase?.clearField(task, TaskField.dueDate);
        } else {
          await _useCase?.update(task.copyWith(dueDate: dueLocal.toUtc()));
        }
        // 到期时间决定「今天 / 最近 7 天」的计数：不刷侧栏就会出现列表已经是 2 条、
        // chips 还写着「今天 1」（2026-10-24 用户报）。详情面板由 `_onViewChanged`
        // 的同视图早退保住，不会被这次刷新关掉。
        _refreshSidebar();
        await load();
      });

  /// 智能清单「今天 / 最近 7 天」：完成后 2s 塌缩移除（§3.1）。
  bool get collapsesCompleted => collapsesCompletedView(viewId);

  void _onViewChanged() {
    final String current = viewId;
    // 计数刷新（写操作后的 sidebar.load）也会发通知，但它不是「切视图」：
    // 照旧清空选中 + load 会把用户正在编辑的详情面板关掉。
    if (current == _lastViewId) return;
    _lastViewId = current;
    detailTaskId = null;
    detailTask = null;
    selectedTaskId = null;
    // 切视图是 fire-and-forget：`load()` 已经留了 `actionError` 并 notify，
    // 这里只负责别让异常落到 Zone。
    unawaited(load().catchError((Object _) {}));
  }

  Future<void> load() async {
    final TaskUseCase? useCase = _useCase;
    if (useCase == null) return;
    try {
      lists = await useCase.findLists();
      final List<Task> all = viewId == kSmartCompleted
          ? await useCase.findCompleted()
          : await useCase.findAllActive();
      final DateTime at = now;
      final List<Task> filtered = filterForView(viewId, all, now: at);
      tasks = switch (viewId) {
        kSmartCompleted => sortCompletedTasks(filtered),
        kSmartToday || kSmartNext7 =>
          sortSmartTasks(filtered, grouped: true, now: at),
        kSmartAll =>
          sortSmartTasks(filtered, grouped: false, now: at),
        _ => sortTasks(filtered, sortMode, smart: false),
      };
      // 常见路径（详情没开 / 详情那条还在列表里）不走 async，免得白多一次
      // 微任务跳转——首屏加载的时序被测试按真实毫秒卡过。
      final String? detailId = detailTaskId;
      detailTask = detailId == null || tasks.any((Task t) => t.id == detailId)
          ? null
          : await useCase.findById(detailId);
      final PaneAnnotations marks = await loadAnnotations(useCase, tasks);
      subtaskProgress = marks.subtaskProgress;
      tagCounts = marks.tagCounts;
      notifyListeners();
    } catch (e) {
      // 仍然 rethrow：调用方（含测试）要能知道这一轮没读到。
      // 同时留一条用户可见的提示——只进控制台的异常等于没处理。
      debugPrint('任务列表刷新失败：$e');
      actionError = '列表刷新失败，请重试';
      notifyListeners();
      rethrow;
    }
  }

  /// 写操作的统一出口：失败只留提示，不向 Zone 抛。
  /// 返回 false 表示这次写没成功（调用方据此决定要不要说「已删除」）。
  Future<bool> _guard(Future<void> Function() body) async {
    try {
      await body();
      return true;
    } on Object catch (e) {
      debugPrint('任务写操作失败：$e');
      actionError = '操作失败，请重试';
      notifyListeners();
      return false;
    }
  }

  // ---- 选中 / 详情（实现在 `task_pane_selection.dart`）----

  /// 「请推一次全屏详情页」的请求计数（M6-C2 通知落点）。
  ///
  /// 为什么用计数器而不是直接调壳的回调：通知回调发生在 `main.dart` 装配的
  /// 对象上，那里没有 `BuildContext`；而壳要的是「模型变了 → 我推页」。
  /// 计数只增不减，壳比对自己上次看到的值即可判定「这是新请求」，
  /// 重复回调（用户连点两条通知）也不会被当成已处理吞掉。
  int detailPageRequest = 0;

  /// 供 part 里的扩展用：`notifyListeners` 是 protected 成员，扩展里调不了。
  void _changed() => notifyListeners();

  /// 写操作后刷侧栏计数。这是副作用不是主路径：失败只记日志，不打断写操作
  /// 本身，也不弹回执（列表已经更新了，计数晚一拍比报错更轻）。但**不许静默**——
  /// 空 catch 让「计数一直是旧的」这类问题查无可查（批 1⑤）。
  void _refreshSidebar() {
    _sidebar.load().catchError((Object e) {
      debugPrint('侧栏计数刷新失败：$e');
    });
  }

  @override
  void dispose() {
    _sidebar.removeListener(_onViewChanged);
    _collapseTimer?.cancel();
    quickAddFocus.dispose();
    super.dispose();
  }
}
