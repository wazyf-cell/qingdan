import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/features/chaoxing/chaoxing_answer_route.dart';

void main() {
  const String phone =
      'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/doHomeWork'
      '?workId=123&courseId=456&classId=789&enc=abc';
  const String desktop =
      'https://mooc1-api.chaoxing.com/mooc-ans/work/doHomeWorkNew'
      '?workId=123&courseId=456&classId=789&enc=abc';

  group('手机版 ↔ 电脑版 URL 改写', () {
    test('手机版单题页改写成电脑版整卷页，参数原样保留', () {
      expect(desktopWorkUrl(phone), desktop);
      expect(phoneWorkUrl(desktop), phone);
    });

    test('不是作业页就不动', () {
      expect(
          desktopWorkUrl(
              'https://mooc1.chaoxing.com/mooc-ans/work/phone/task-work?x=1'),
          isNull);
      expect(desktopWorkUrl('https://mooc1.chaoxing.com/mooc2/studentcourse'),
          isNull);
      expect(desktopWorkUrl(''), isNull);
      expect(desktopWorkUrl(null), isNull);
      expect(phoneWorkUrl(phone), isNull);
    });

    test('两个方向的改写互为逆运算', () {
      expect(phoneWorkUrl(desktopWorkUrl(phone)), phone);
    });
  });

  group('整卷探测结果判定', () {
    test('多道题且不在手机页 → 整卷', () {
      expect(
          paperProbeLooksFull(
              '{"url":"https://x/work/doHomeWorkNew","count":49,"phone":false}'),
          isTrue);
    });

    test('只有一道题 → 不是整卷', () {
      expect(paperProbeLooksFull('{"count":1,"phone":false}'), isFalse);
      expect(paperProbeLooksFull('{"count":0,"phone":false}'), isFalse);
    });

    test('仍在手机页 → 不是整卷，哪怕数量够', () {
      expect(paperProbeLooksFull('{"count":49,"phone":true}'), isFalse);
    });

    test('坏结果/null → 不是整卷', () {
      expect(paperProbeLooksFull(null), isFalse);
      expect(paperProbeLooksFull('not json'), isFalse);
      expect(paperProbeLooksFull('{"error":"boom","count":0,"phone":false}'),
          isFalse);
    });
  });

  group('整卷在 iframe 里（详情页那一页就是这种壳）', () {
    const String inFrame =
        '{"url":"https://mooc1.chaoxing.com/visit/stucoursemiddle","count":0,'
        '"phone":false,"frameCount":49,'
        '"frameUrl":"https://mooc1.chaoxing.com/mooc-ans/work/doHomeWorkNew?workId=1"}';

    test('解析 iframe 题数与地址', () {
      final PaperProbe p = parsePaperProbe(inFrame);
      expect(p.count, 0);
      expect(p.frameCount, 49);
      expect(p.frameUrl,
          'https://mooc1.chaoxing.com/mooc-ans/work/doHomeWorkNew?workId=1');
      expect(p.looksFull, isFalse);
      expect(p.paperInFrame, isTrue);
    });

    test('子页面只换一次：换过就不再折腾', () {
      final PaperProbe p = parsePaperProbe(inFrame);
      expect(frameRouteFor(p, frameTried: false).$1, RouteStep.loadPaperFrame);
      expect(frameRouteFor(p, frameTried: true).$1, RouteStep.none);
    });

    test('本页就是整卷时不动；iframe 题数不够也不动', () {
      final PaperProbe top =
          parsePaperProbe('{"count":49,"phone":false,"frameCount":0}');
      expect(frameRouteFor(top, frameTried: false).$1, RouteStep.none);
      final PaperProbe one =
          parsePaperProbe('{"count":0,"phone":false,"frameCount":1,'
              '"frameUrl":"https://x/y"}');
      expect(frameRouteFor(one, frameTried: false).$1, RouteStep.none);
    });

    test('没有地址的 iframe（跨源读不到 src）不算整卷', () {
      final PaperProbe p =
          parsePaperProbe('{"count":0,"phone":false,"frameCount":9,"frameUrl":""}');
      expect(p.paperInFrame, isFalse);
      expect(frameRouteFor(p, frameTried: false).$1, RouteStep.none);
    });
  });

  group('「答题」打开哪一页（详情页按答题时先问眼前这一页）', () {
    const String live = 'https://mooc1.chaoxing.com/visit/stucoursemiddle?x=1';

    test('本页就是整卷 → 眼前这一页', () {
      expect(
          answerEntryUrl(
              parsePaperProbe('{"count":49,"phone":false}'), live),
          live);
    });

    test('整卷在子页面里 → 子页面自己的地址', () {
      const String frame = 'https://x/work/doHomeWorkNew?a=1';
      final PaperProbe p = parsePaperProbe('{"count":0,"phone":false,'
          '"frameCount":49,"frameUrl":"$frame"}');
      expect(answerEntryUrl(p, live), frame);
    });

    test('都没读到 → 仍是眼前这一页；连地址都没有时返回 null', () {
      expect(answerEntryUrl(const PaperProbe(), live), live);
      expect(answerEntryUrl(const PaperProbe(), null), isNull);
    });
  });

  group('「待重做」卷识别', () {
    test('页头写着请重做 → redo 为真', () {
      final PaperProbe p = parsePaperProbe(
          '{"count":49,"phone":false,"frameCount":0,"frameUrl":"","redo":true}');
      expect(p.redo, isTrue);
      expect(p.looksFull, isTrue, reason: '卷子照样是整卷，只是点不动');
    });

    test('普通整卷 / 坏结果 → redo 为假', () {
      expect(parsePaperProbe('{"count":49,"phone":false}').redo, isFalse);
      expect(parsePaperProbe('{"redo":false}').redo, isFalse);
      expect(parsePaperProbe(null).redo, isFalse);
      expect(parsePaperProbe('not json').redo, isFalse);
    });
  });

  group('点完「重做」后的重新探测（页面不重载也要解锁）', () {
    const String redoRaw = '{"count":49,"phone":false,"redo":true}';
    const String okRaw = '{"count":49,"phone":false}';

    test('同一卷：待重做 → 页内点过重做 → 再探测就是可作答', () {
      final AnswerRouteGate gate = AnswerRouteGate();
      expect(gate.applyProbe(parsePaperProbe(redoRaw)), isTrue);
      expect(gate.redo, isTrue);
      expect(gate.note, contains('待重做'));
      expect(gate.applyProbe(parsePaperProbe(okRaw)), isFalse,
          reason: '开跑前重新探测必须覆盖加载时锁存的 true');
      expect(gate.redo, isFalse);
      expect(gate.note, contains('按整卷批量作答'));
    });

    test('探测读不到整卷（页面已跳走/脚本失败）→ 保留原结论，别贸然放行', () {
      final AnswerRouteGate gate = AnswerRouteGate();
      expect(gate.applyProbe(parsePaperProbe(redoRaw)), isTrue);
      expect(gate.applyProbe(const PaperProbe()), isTrue);
      expect(gate.redo, isTrue);
    });

    test('不是整卷的页面（单题页）不会凭空标成待重做', () {
      final AnswerRouteGate gate = AnswerRouteGate();
      expect(
          gate.applyProbe(
              parsePaperProbe('{"count":1,"phone":true,"redo":true}')),
          isFalse);
      expect(gate.redo, isFalse);
    });
  });

  group('探测题数（用于回退文案）', () {
    test('正常数字取出来', () {
      expect(paperProbeCount('{"count":49,"phone":false}'), 49);
      expect(paperProbeCount('{"count":1,"phone":true}'), 1);
    });

    test('3004 错误页 / 解析不出 → 0（页面根本没渲染题）', () {
      expect(paperProbeCount('{"count":0,"phone":false}'), 0);
      expect(paperProbeCount('{"error":"boom","count":0,"phone":false}'), 0);
      expect(paperProbeCount('not json'), 0);
      expect(paperProbeCount(null), 0);
    });

    test('与 paperProbeLooksFull 口径一致：>=2 且非手机页', () {
      for (final String raw in <String>[
        '{"count":0,"phone":false}',
        '{"count":1,"phone":false}',
        '{"count":2,"phone":false}',
        '{"count":2,"phone":true}',
      ]) {
        final int n = paperProbeCount(raw);
        final bool full = paperProbeLooksFull(raw);
        expect(full, n >= 2 && !raw.contains('"phone":true'), reason: raw);
      }
    });
  });

  group('「答题」带哪个地址（M7.5 Q9）', () {
    const String work =
        'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/doHomeWork?workId=9';
    const String probedUrl =
        'https://mooc1-api.chaoxing.com/mooc-ans/work/doHomeWorkNew?workId=9';
    const String shell =
        'https://mooc1-api.chaoxing.com/mooc-ans/android/mtaskmsgspecial'
        '?enc_task=deadbeef';

    test('三档都在：用抽正文时解析出的真实题目页', () {
      expect(
          preferredAnswerUrl(workUrl: work, probed: probedUrl, fallback: shell),
          work);
    });

    test('没有 workUrl：用详情页 WebView 探测到的地址', () {
      expect(preferredAnswerUrl(probed: probedUrl, fallback: shell), probedUrl);
    });

    test('前两档都没有：退回作业壳页', () {
      expect(preferredAnswerUrl(fallback: shell), shell);
    });

    test('三档全空 → null（答题页自己会显示「没有可答题的题目页」）', () {
      expect(preferredAnswerUrl(), isNull);
      expect(preferredAnswerUrl(workUrl: '', probed: '', fallback: ''), isNull);
    });

    test('workUrl 是手机版单题页时不会被改写成电脑版（就地作答）', () {
      final String? url = preferredAnswerUrl(workUrl: work, fallback: shell);
      expect(url, work);
      expect(url, isNot(desktopWorkUrl(work)));
    });
  });
}
