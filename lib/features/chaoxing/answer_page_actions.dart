part of 'chaoxing_answer_page.dart';

/// 答题页上「跑一轮」的那一整组动作：开跑 / 停止 / 暂停 / 继续 / 重答 / 翻页 / 导出。
///
/// 单独成 part 只为守住 300 行：页面本体剩下的是「怎么把 WebView 摆出来、
/// 路由判定怎么换地址」，这一半是「拿到结果之后动页面」。拆开之后两边都
/// 读得动，也免得改一个按钮要先翻过 200 行装配代码。
///
/// 与页面共享的只有四项：[web]、[gate]、[loadUrl]、[pageLog]——它们由 State
/// 持有（WebView 生命周期、路由判定状态都是页面自己的事），这里声明成抽象
/// 访问器，不去重复定义。
mixin _AnswerPageActions on State<ChaoxingAnswerPage> {
  InAppWebViewController? get web;
  AnswerRouteGate get gate;
  String? get loadUrl;
  set loadUrl(String? value);
  AnswerPageLog get pageLog;

  AnswerRunResult? _result;

  /// 正在跑的那一轮控制器；「停止」按的就是它，跑完立刻置空。
  AnswerController? _active;
  bool _running = false;

  /// 开跑前的准备阶段（读「待重做」、装配会话都要 await）。
  /// 这段时间 [_running] 还是 false，没有它连点两下「开始答题」会同时跑两轮。
  bool _starting = false;

  /// 留档期间不让页面加载改写 Note，否则翻页进度会被顶掉。
  bool _walking = false;

  bool _paused = false;

  /// 已经确认预览、正在往页面里写：顶栏与三段进度据此说「回填」。
  bool _filling = false;

  /// 整卷预览正开着：顶栏据此收起暂停 / 停止（遮罩盖住，点了也到不了）。
  bool _previewing = false;
  int _done = 0;
  int _total = 0;

  /// 最近一题的来源短名（题库名 / AI / —），顶栏那句「求解 n/m · 来源」用它。
  String? _source;
  String? _note;

  /// 重试电脑版整卷（M7.5 §3.6）：失败 note 里带着上次的地址，这里再试一次。
  void retryDesktop(String? current) {
    final String? desktop = gate.retryDesktop(current);
    if (desktop == null) return;
    setState(() {
      _note = gate.note;
      loadUrl = desktop;
    });
  }

  Future<void> start() async {
    // 重入闸门：准备阶段有两个 await，这期间 [_running] 还是 false；
    // 不挡的话连点两下会同时跑两轮（重复读题、重复预览、重复填写）。
    if (_running || _starting || _walking) return;
    _starting = true;
    // 「待重做」卷先拦一道；超星点「重做」不一定换 URL，所以开跑前现问一遍页面。
    final InAppWebViewController? w = web;
    final bool redo = w == null ? gate.redo : await gate.recheckRedo(w);
    if (!mounted) return;
    if (redo) {
      final String? block =
          w != null ? await redoGate(context, w, gate) : '页面还没加载好，稍等一下再点「开始答题」';
      if (!mounted) return;
      if (block != null) {
        _starting = false;
        setState(() => _note = block);
        return;
      }
    }
    AnswerController? controller;
    try {
      controller = await _makeController();
    } catch (e) {
      _starting = false;
      if (mounted) setState(() => _note = '装配作答失败：$e');
      return;
    }
    if (controller == null) {
      _starting = false;
      return;
    }
    _active = controller;
    _starting = false;
    setState(() {
      _running = true;
      _paused = false;
      _result = null;
      _source = null;
      _note = '正在识别题目…';
      _filling = false;
      _done = 0;
      _total = 0;
    });
    try {
      final AnswerRunResult result = await controller.run(
        onProgress: (int done, int total) {
          if (!mounted) return;
          setState(() {
            _done = done;
            _total = total;
            _source = _active?.lastSource ?? _source;
            // 暂停时进度回调仍可能晚一拍进来，不能把「已暂停」顶成「正在…」。
            _note = _paused
                ? '已暂停：点「继续」接着填'
                : _filling
                    ? '正在回填 $done/$total…'
                    : '正在作答 $done/$total…';
          });
        },
        // 预取链路专用：整卷答完、页面还没动之前先摆出来确认。
        beforeFill: (PaperPreview preview) async {
          if (mounted) setState(() => _previewing = true);
          final bool go = await confirmPaperPreview(
            context,
            preview,
            // 预览盖住顶栏，停止只能靠信号：面板会自己弹掉，走「已停止」收尾。
            stop: _active?.stopSignal,
            onNote: (String note) {
              if (mounted) setState(() => _note = note);
            },
          );
          // 确认之后才开始写页面：从这一刻起顶栏说的是「回填」，
          // 计数值也换成回填自己的（两段各自从 0 起）。
          if (mounted) {
            setState(() {
              _previewing = false;
              if (go) {
                _filling = true;
                _done = 0;
              }
            });
          }
          return go;
        },
      );
      if (!mounted) return;
      setState(() {
        _running = false;
        _paused = false;
        _filling = false;
        _result = result;
        _note = answerNoteOf(result);
      });
      await _rememberPaper(result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _paused = false;
        _filling = false;
        _note = '作答中断：$e';
      });
    } finally {
      _active = null;
    }
  }

  /// 记下这一卷的真实题数，详情页据此显示「整卷 49 题」（M7.5 Q8）。
  Future<void> _rememberPaper(AnswerRunResult result) async {
    final int total = result.summary.total;
    if (total <= 0) return;
    final int subjective =
        result.questions.where((QuestionSnapshot q) => q.subjective).length;
    await AnswerPaperMetaStore()
        .save(widget.task.id, PaperMeta(total: total, subjective: subjective));
  }

  /// 停止本轮：不再等模型；已落进页面的答案原样保留，未填的逐题注明。
  void stop() {
    final AnswerController? c = _active;
    if (c == null) return;
    c.stop();
    setState(() {
      _paused = false;
      _note = '正在停止…（已填的答案会保留）';
    });
  }

  /// 暂停：当前这一题填完就停手。已算好的答案留在页面里。
  void pause() {
    final AnswerController? c = _active;
    if (c == null) return;
    c.pause();
    setState(() {
      _paused = true;
      _note = '已暂停：当前这题填完就停，点「继续」从下一题接着走';
    });
  }

  void resume() {
    final AnswerController? c = _active;
    if (c == null) return;
    c.resume();
    setState(() {
      _paused = false;
      _note = '继续作答…';
    });
  }

  /// 装配一次答题会话；缺配置时提示并返回 null。
  Future<AnswerController?> _makeController() async {
    final InAppWebViewController? w = web;
    if (w == null) return null;
    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: context.read<AnswerProfilesModel>(),
      banks: context.read<AnswerBankModel>(),
      bridge: ChaoxingPrefetchBridge(w),
      imageFetcher: fetchImageAsDataUrl,
      openReader: openHiddenIndexReader,
      // 会话层已经拼好「哪个库 + 原因」；这里再套一层会变成
      // 「题库不可用（甲库：题库不可用（…）），其余题交给 AI」。
      onBankError: _toast,
    );
    if (setup.message != null) _toast(setup.message!);
    return setup.controller;
  }

  /// 清空重答：先按页面自己的 toggle / UEditor 把已填内容清掉，再整轮重跑。
  Future<void> clearAndRestart() async {
    final AnswerRunResult? result = _result;
    if (result == null || _running || _starting || _walking || result.singleMode) {
      return;
    }
    if (!await confirmClearAndRestart(context) || !mounted) return;
    final AnswerController? controller = await _makeController();
    if (controller == null) return;
    setState(() {
      _running = true;
      _done = 0;
      _total = result.questions.length;
      _note = '正在清空已填答案…';
    });
    // 清空也要能停：不挂 _active 的话「停止 / 暂停」拿到 null 直接返回，
    // 长清空（49 题逐题 toggle + saveQuestion）就只能干等。
    _active = controller;
    final AnswerClearResult cleared;
    try {
      cleared = await controller.clearAll(result.questions);
    } finally {
      _active = null;
    }
    if (!mounted) return;
    if (cleared.hasErrors) {
      setState(() {
        _running = false;
        _note = cleared.errors.first;
      });
      return;
    }
    setState(() => _running = false);
    await start();
  }

  /// 单题重答：只重算这一条并填回页面，不重跑整轮。
  Future<void> reanswer(int position) async {
    final AnswerRunResult? result = _result;
    if (result == null || _running || _starting || _walking) return;
    final AnswerController? controller = await _makeController();
    if (controller == null) return;
    setState(() {
      _running = true;
      _note = '正在重答第 ${result.answers[position].index} 题…';
    });
    // 同上：重答期间「停止」按的必须是这一个控制器。
    _active = controller;
    AnswerRunResult? next;
    try {
      next = await reanswerAtPosition(
        controller: controller,
        result: result,
        position: position,
        onNote: (String n) { if (mounted) setState(() => _note = n); },
      );
    } finally {
      _active = null;
    }
    if (!mounted) return;
    setState(() {
      _running = false;
      _result = next ?? result;
      _note = next == null ? '没能翻到那一题，结果未变' : answerNoteOf(next);
    });
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}
