/// 进页自动开跑的一次性判定（M7.5 Q1）。
///
/// 为什么单独抽出来：真正的调用点在 `chaoxing_answer_page.dart`，要等
/// WebView 加载完、路由判定落地才触发；那条路在单测里跑不起来（平台视图）。
/// 但规则本身是纯判断，放进页面里就只能靠真机试——所以拆成纯函数，把
/// 「什么条件下才自动开」这条口径钉在测试里。
library;

/// 是否允许自动开跑一次。
///
/// 五个条件缺一不可：
/// - [enabled]：编译期开关（`--dart-define=answerAutostart=0`）关掉时永不自动开；
/// - [autoStarted]：已经自动开过一次就不再开（取消预览 / 停止之后也不复活）；
/// - [running]：正在作答时不重复开；
/// - [walking]：逐题定位（翻到第 N 题）期间不能插一次开跑；
/// - [hasUrl]：连地址都没有（详情页没给出可答题的页面）就只显示空态提示。
bool shouldAutostart({
  required bool enabled,
  required bool autoStarted,
  required bool running,
  required bool walking,
  required bool hasUrl,
}) =>
    enabled && !autoStarted && !running && !walking && hasUrl;
