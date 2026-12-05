/// 答题入口的「双路径」：能走电脑版整卷就走整卷，走不通回退手机版单题。
///
/// 2026-11-30 实测（curl，同一 URL 换桌面 UA 与安卓手机 UA 返回字节完全相同，
/// 4070 vs 4070）：学习通按**路径**决定模板，不是 UA、也不是客户端检测。
///   - 手机壳页 `jump()` 拼的是 `/mooc-ans/work/phone/doHomeWork`（单题分页）
///   - 桌面整卷在 `/mooc-ans/work/doHomeWorkNew`，参数集相同
/// 所以我们可以自己改写 URL 去要整卷；整卷一次抓全卷、批量作答，比逐页翻稳。
///
/// 2026-12-01 补证（应用内 WebView 抓页面，`.tmp/run3/pages/01.html`）：把手机版
/// query 逐字搬到 `doHomeWorkNew` 后，返回的是
/// `<title>温馨提示</title>` +「您长时间没有操作，或没有此页面访问权限…[3004]」，
/// 页面里 `_HOST_CP2_ = _CP_`（只剩路径、没有 host）。**没有**发生重定向，
/// 所以只能确定「这条改写不成立」，不能断言桌面整卷模板不存在——
/// host / `enc` 是否绑路由仍未测。结论：手机版 index 直达是可用的那条路，
/// 桌面这条留着试一次、失败就回退，别在它上面耗。
///
/// 2026-12-01 再补（HONOR 真机截图）：用户在详情页看到的就是**整张卷子**
/// （49 题一次渲染完），可「答题」按钮进的是任务入口页（`待重做` 手机壳），
/// 于是一路走到单题链路。详情页那一页的题目可能就在本页，也可能在**同源
/// iframe** 里（课程中间页 `visit/stucoursemiddle` 就是这种壳）。所以探测要
/// 连 iframe 一起数，且找到子页面就直接把 WebView 换过去——换过去以后
/// 卷子在顶层文档里，提取/填写脚本一个字都不用改。
library;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'chaoxing_answer_probe.dart';

export 'chaoxing_answer_probe.dart';

const String _phoneWorkPath = '/mooc-ans/work/phone/doHomeWork';
const String _desktopWorkPath = '/mooc-ans/work/doHomeWorkNew';

/// 手机版单题页 → 电脑版整卷页；不是手机版作业页时返回 null。
String? desktopWorkUrl(String? url) {
  if (url == null) return null;
  final String u = url.trim();
  if (!u.contains(_phoneWorkPath)) return null;
  return u.replaceFirst(_phoneWorkPath, _desktopWorkPath);
}

/// 电脑版整卷页 → 手机版单题页；不是电脑版作业页时返回 null。
String? phoneWorkUrl(String? url) {
  if (url == null) return null;
  final String u = url.trim();
  if (!u.contains(_desktopWorkPath)) return null;
  return u.replaceFirst(_desktopWorkPath, _phoneWorkPath);
}

/// 非作业页（课程中间页 / 任务入口页）上的下一步：本页整卷 / 子页面整卷 / 不动。
///
/// 单独抽成纯函数，路由状态机里只剩「什么时候调用」。
(RouteStep, String?) frameRouteFor(PaperProbe p, {required bool frameTried}) {
  if (p.looksFull) return (RouteStep.none, null);
  if (!frameTried && p.paperInFrame) return (RouteStep.loadPaperFrame, p.frameUrl);
  return (RouteStep.none, null);
}

/// 「答题」该打开哪一页：本页就是整卷 → 眼前这一页；整卷在子页面里 →
/// 子页面自己的地址；都没读到 → 仍是眼前这一页（答题页还会再探测一次）。
///
/// 这一步是「为什么变成逐题答题」的正面回答：用户是在详情页那一页看着整卷，
/// 而答题页此前拿到的是任务入口地址，两条路根本不是同一页。现在先问一遍
/// 眼前这一页，把整卷所在地址交给它。
String? answerEntryUrl(PaperProbe probe, String? live) {
  if (probe.looksFull) return live;
  if (probe.paperInFrame) return probe.frameUrl;
  return live;
}

/// 对详情页那个 WebView 探测一次，返回「答题」要打开的地址。
///
/// [web] 为 null（测试里注入的占位 WebView）或脚本抛错时原样返回 [live]：
/// 探测只是把地址选准，不能因为它失败就不让用户答题。
Future<String?> resolveAnswerUrl(
    InAppWebViewController? web, String? live) async {
  if (web == null) return live;
  try {
    // 超时口径与 AnswerRouteGate._probe 一致：读不到就用眼前这一页，
    // 不能让「点答题」卡在跳转中的页面上。
    final Object? raw = await web
        .evaluateJavascript(source: kPaperProbeJs)
        .timeout(const Duration(milliseconds: 2500), onTimeout: () => null);
    return answerEntryUrl(parsePaperProbe(raw?.toString()), live);
  } on Exception {
    return live;
  }
}

/// 「答题」该带哪个地址进答题页：三档优先级，谁更准用谁。
///
/// ① [workUrl]：抽正文时服务端已解析出的真实题目页（`/work/phone/doHomeWork…`）。
/// 这一档不需要再经壳页 `jump()`，答题页打开即是题目本身。
/// ② [probed]：详情页 WebView 里探测到的整卷 / 同源子页面。
/// ③ [fallback]：作业壳页（老路径，答题页得替用户点掉 `jump()`）。
///
/// 抽成纯函数是为了让「优先级」能被单测钉住：页面里那一行调用只是把三档喂进来。
///
/// 空串按「没有」处理：`ChaoxingWorkDetail.workUrl` 允许为空串（旧解析路径
/// 拿不到地址时就是 `''` 而不是 `null`），把它当成命中会让答题页拿着空地址
/// 直接白屏，所以这里先归一化再比。
String? preferredAnswerUrl(
    {String? workUrl, String? probed, String? fallback}) {
  String? pick(String? s) => (s == null || s.trim().isEmpty) ? null : s;
  return pick(workUrl) ?? pick(probed) ?? pick(fallback);
}

/// 一次加载后要做什么。
enum RouteStep {
  /// 原地不动。
  none,

  /// 换到电脑版整卷重新加载。
  loadDesktop,

  /// 换回手机版单题重新加载。
  loadPhone,

  /// 卷子在同源 iframe 里：把 WebView 换到那个子页面的地址。
  loadPaperFrame,
}

/// 路由判定状态机。
///
/// 只在「第一次落到单题作业页」时试一次电脑版、在非作业页试一次子页面，
/// 判定完就不再折腾：否则页面重定向会把 WebView 来回弹，用户看着像死循环。
class AnswerRouteGate {
  bool _desktopTried = false;
  bool _failed = false;

  /// 已经往子页面跳了几次（课程中间页 → 作业子页最多两层，再多就是在绕圈）。
  int _frameHops = 0;
  String? _note;

  /// 最后一次尝试的电脑版地址：失败说明里要带上它，否则用户和开发者都只能猜
  /// 「到底是哪一条 URL 不可用」。截断到 80 字，太长会把 note 撑成两行。
  String? _attemptedDesktop;

  /// 判定结果的说明，给界面显示一句话。
  String? get note => _note;

  /// 电脑版试过且失败：界面据此给一个「重试整卷」按钮。
  bool get canRetryDesktop => _desktopTried && _failed;

  /// 重新试一次电脑版整卷：把判定状态复位，返回要加载的地址（不可试时 null）。
  ///
  /// 为什么允许重试：失败原因里已经写明「探测到 0 道题」这类信息，但那是**这一次**
  /// 的结论——网络抖动、页面还没渲染完都会造成同样的现象。给一个手动重试入口，
  /// 用户不必退出答题页重进。
  String? retryDesktop(String? currentUrl) {
    final String? desktop = desktopWorkUrl(currentUrl);
    if (desktop == null) return null;
    _desktopTried = true;
    _failed = false;
    _attemptedDesktop = desktop;
    _note = '正在重试电脑版整卷…';
    return desktop;
  }

  static String _short(String url) =>
      url.length <= 80 ? url : '${url.substring(0, 80)}…';

  /// 这一页是「待重做」卷：选项点不动，得先点页面里的「重做」。
  /// 界面据此在开跑前拦一道（否则跑完 49 题、页面一个勾没有）。
  bool get redo => _redo;
  bool _redo = false;

  /// 探测脚本最多等这么久。
  ///
  /// 2026-12-02 真机：进答题页自动开跑，页面还在跳转时 `evaluateJavascript`
  /// **永远不会返回**（WebView 换文档期间这个 Future 不 complete），
  /// `recheckRedo` 就一直挂着——界面停在「开始答题」，用户得手动再点一次。
  /// 探测只是「这卷是不是待重做」的补充判断，读不到就按「不是」处理，
  /// 绝不能拿它挡住开跑。
  static const Duration _probeTimeout = Duration(milliseconds: 2500);

  Future<PaperProbe> _probe(InAppWebViewController controller) async {
    try {
      final Object? raw = await controller
          .evaluateJavascript(source: kPaperProbeJs)
          .timeout(_probeTimeout, onTimeout: () => null);
      return parsePaperProbe(raw?.toString());
    } on Exception {
      return const PaperProbe();
    }
  }

  bool _applyFull(PaperProbe p) {
    _redo = p.redo;
    _note = p.redo
        ? '整卷：本页读到 ${p.count} 题，但这卷是「待重做」状态——'
            '点选项只会高亮不会选中，请先点页面里的「重做」再开始答题'
        : '整卷：本页读到 ${p.count} 题，按整卷批量作答';
    return _redo;
  }

  /// 用一次探测结果刷新「整卷 / 待重做」状态。
  ///
  /// 单独留出来，一是 [recheckRedo] 要用，二是单测可以直接喂结果验证
  /// 「结论会跟着页面走」——真机上的那次探测没法在单测里跑。
  bool applyProbe(PaperProbe p) => p.looksFull ? _applyFull(p) : _redo;

  /// 重新问一遍页面「这卷还是待重做吗」。
  ///
  /// 页头那句「未达到及格线，请重做」会随着用户点页面里的「重做」消失，而超星
  /// 点重做**不一定换 URL**（就地刷新/弹确认）。如果只认 `onLoaded()` 里锁存的
  /// 结论，用户点完重做回来点「开始答题」仍会被拦，从此再也开不了这一卷。
  /// 所以开跑前以页面的当前状态为准。读不到整卷（探测失败/已经跳走）时保留原结论。
  Future<bool> recheckRedo(InAppWebViewController controller) async =>
      applyProbe(await _probe(controller));

  /// 每次页面加载完调用。返回要换的步与目标地址。
  Future<(RouteStep, String?)> onLoaded(
      InAppWebViewController controller, String? loadedUrl) async {
    final String u = loadedUrl ?? '';
    // 手机壳页还没跳到答题页，等它自己跳（webview 那边会自动点 jump()）。
    if (u.contains('/work/phone/task-work')) return (RouteStep.none, null);

    final String? desktop = desktopWorkUrl(u);
    if (desktop != null && !_desktopTried) {
      _desktopTried = true;
      _attemptedDesktop = desktop;
      _note = '正在尝试电脑版整卷…';
      return (RouteStep.loadDesktop, desktop);
    }

    // 试过了电脑版，却又回到了手机版（服务端重定向 / 未登录）→ 认输，直接用手机版。
    if (_desktopTried && !_failed && u.contains(_phoneWorkPath)) {
      _failed = true;
      final String tried = _attemptedDesktop == null
          ? ''
          : '，地址 ${_short(_attemptedDesktop!)}';
      _note = '电脑版整卷不可用（服务端弹回手机版$tried），'
          '改用手机版整卷预取';
      return (RouteStep.none, null);
    }

    if (u.contains(_desktopWorkPath)) {
      final PaperProbe p = await _probe(controller);
      if (p.looksFull) {
        _note = '电脑版整卷已加载（${p.count} 题），按整卷批量作答';
        return (RouteStep.none, null);
      }
      // 不是我们换过去的（例如直接从子页面进来）：不折腾，留在原页。
      if (!_desktopTried) return (RouteStep.none, null);
      _failed = true;
      // 带上探测到的题数与尝试过的地址：0 道说明页面根本没渲染出题（多为
      // 3004 无权限页），1 道说明整卷模板退化成了单题；地址让人能直接复现。
      final String tried = _attemptedDesktop == null
          ? ''
          : '，地址 ${_short(_attemptedDesktop!)}';
      _note = '电脑版整卷不可用（探测到 ${p.count} 道题$tried），'
          '改用手机版整卷预取';
      return (RouteStep.loadPhone, phoneWorkUrl(u));
    }

    // 手机版单题页：由单题链路（预取 / 逐页翻）接管，不再看子页面。
    if (u.contains(_phoneWorkPath)) return (RouteStep.none, null);

    // 其余页面（课程中间页 / 任务入口页 / 详情页那一页）：
    // 题目可能就在本页，也可能在同源 iframe 里。
    final PaperProbe p = await _probe(controller);
    if (p.looksFull) {
      // 「待重做」卷：选项只高亮不选中，先劝人点页面里的「重做」，
      // 否则一轮跑完 41 题「成功」、页面一个勾没有（2026-12-01 真机）。
      _applyFull(p);
      return (RouteStep.none, null);
    }
    final (RouteStep step, String? next) =
        frameRouteFor(p, frameTried: _frameHops >= 2);
    if (step == RouteStep.loadPaperFrame && next != null) {
      _frameHops++;
      _note = '整卷在子页面里（${p.frameCount} 题），正在打开…';
      return (step, next);
    }
    if (p.count > 0 || p.frameCount > 0) {
      _note = '本页只读到 ${p.count} 题、子页面 ${p.frameCount} 题，'
          '不足整卷（至少 2 题）';
    }
    return (RouteStep.none, null);
  }
}
