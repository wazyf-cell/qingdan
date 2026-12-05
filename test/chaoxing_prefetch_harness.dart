import 'dart:convert';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_prefetch.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_prefetch_bridge.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_solver.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

/// 一份可用的导航参数（数值与真机夹具一致）。
const String kNavJson = '{"index":0,"total":3,'
    '"courseId":"251764121","classId":"119468703","workId":"59047151",'
    '"workAnswerId":"55727797","knowledgeid":"0",'
    '"enc":"acfde30158af8337333c6cb85f8b651d","source":"0",'
    '"origin":"https://mooc1-api.chaoxing.com",'
    '"path":"/mooc-ans/work/phone/doHomeWork"}';

/// 造一页提取结果。
String pageJson(int current, int total, {String qid = ''}) =>
    jsonEncode(<String, Object?>{
      'current': current,
      'total': total,
      'questions': <Object?>[
        <String, Object?>{
          'index': current,
          'qid': qid.isEmpty ? 'q$current' : qid,
          'scope': '',
          'type': '单选题',
          'stem': '第 $current 题',
          'options': <Object?>[
            <String, Object?>{'letter': 'A', 'text': '甲$current'},
            <String, Object?>{'letter': 'B', 'text': '乙$current'},
          ],
        },
      ],
    });

/// 预取假桥：`loadIndex(n)` 把游标挪到第 n 页，`nextSingle` 模拟「保存并前进」。
///
/// [extractCallsBeforeMatch] 模拟真机时序：`loadUrl` 之后老页面还会应答几次
/// 提取脚本，新页面才真的顶上。
class FakePrefetchBridge implements PrefetchBridge, AnswerPageBridge {
  FakePrefetchBridge({
    required this.pages,
    this.navJson = kNavJson,
    this.failIndex,
    this.failNextAt,
    this.extractCallsBeforeMatch = 0,
  });

  final List<String> pages;
  final String? navJson;

  /// 第 n 题（0 基）返回 null，模拟「换不过去」。
  final bool Function(int index)? failIndex;

  /// 第 k 次 nextSingle 返回「没前进」。
  final bool Function(int call)? failNextAt;

  final int extractCallsBeforeMatch;

  /// 每次 `loadIndex(n)` 进来时回调，测试用它在中途按「停止」。
  void Function(int index)? onLoad;

  int cursor = 0;

  /// 已请求但还没「顶上」的页码。
  int? _pending;
  int _stale = 0;
  int nextCalls = 0;
  final List<int> loads = <int>[];
  final List<Map<String, Object?>> fills = <Map<String, Object?>>[];

  @override
  Future<NavParams?> readNav() async => parseNavParams(navJson);

  @override
  Future<SinglePageData?> loadIndex(int index) async {
    loads.add(index);
    onLoad?.call(index);
    if (index < 0 || index >= pages.length) return null;
    if (failIndex?.call(index) ?? false) return null;
    _pending = index;
    _stale = extractCallsBeforeMatch;
    if (_stale == 0) {
      cursor = index;
      _pending = null;
    }
    return awaitIndexPage(
      extract: extractSingle,
      want: index + 1,
      settle: Duration.zero,
      gap: Duration.zero,
      tries: 6,
    );
  }

  @override
  Future<String?> currentUrl() async =>
      'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/doHomeWork?x=1';

  @override
  Future<String?> extractSingle() async {
    if (_stale > 0) {
      _stale--;
      final String old = pages[cursor]; // 老页面还在应答
      if (_stale == 0 && _pending != null) {
        cursor = _pending!;
        _pending = null;
      }
      return old;
    }
    return pages[cursor];
  }

  @override
  Future<String?> fillSingle(Map<String, Object?> payload) async {
    fills.add(payload);
    return '{"ok":true,"detail":"ok"}';
  }

  @override
  Future<String?> nextSingle() async {
    nextCalls++;
    if (failNextAt?.call(nextCalls) ?? false) {
      return '{"changed":false,"fired":false,"detail":"没找到"}';
    }
    if (cursor >= pages.length - 1) {
      return '{"changed":false,"fired":false,"detail":"已是最后一题"}';
    }
    cursor++;
    return '{"changed":true,"fired":true,"detail":"ok"}';
  }

  @override
  Future<String?> prevSingle() async =>
      '{"changed":false,"fired":false,"detail":"x"}';

  @override
  Future<String?> jumpByAnswerCard({
    required int current,
    required int total,
    required List<int> answered,
  }) async =>
      '{"changed":false,"picked":0,"detail":"没有可跳的题"}';

  @override
  Future<String?> extract() async => '[]';

  @override
  Future<String?> fillOne(Map<String, Object?> payload) async =>
      '{"ok":true,"detail":"ok"}';

  @override
  Future<String?> clearOne(String qid) async => '{"ok":true}';

  @override
  Future<void> reveal(String qid, {String scope = ''}) async {}
}

/// 只查题库的求解器：不碰网络，每题固定给 A。
AnswerSolver bankSolver() => AnswerSolver(
      bank: (QuestionSnapshot q) async => QuestionAnswer(
        index: q.index,
        qid: q.qid,
        letters: const <String>['A'],
        blanks: const <String>[],
        confidence: 0.9,
        explanation: '题库',
      ),
    );
