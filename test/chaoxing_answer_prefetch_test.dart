import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/features/chaoxing/chaoxing_answer_prefetch.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_stop.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

import 'chaoxing_prefetch_harness.dart';

void main() {
  group('parseNavParams', () {
    test('六个 hidden 字段齐了才算可用', () {
      final NavParams? p = parseNavParams(kNavJson);
      expect(p, isNotNull);
      expect(p!.complete, isTrue);
      expect(p.total, 3);
    });

    test('缺 enc 直接判不可用', () {
      final NavParams? p = parseNavParams(kNavJson.replaceAll(
          '"enc":"acfde30158af8337333c6cb85f8b651d"', '"enc":""'));
      expect(p, isNull);
    });

    test('缺 workAnswerId 判不可用', () {
      final NavParams? p =
          parseNavParams(kNavJson.replaceAll('"workAnswerId":"55727797"',
              '"workAnswerId":""'));
      expect(p, isNull);
    });

    test('路径不是手机版作业页判不可用', () {
      final NavParams? p = parseNavParams(kNavJson
          .replaceAll('/mooc-ans/work/phone/doHomeWork', '/mooc2-ans/foo'));
      expect(p, isNull);
    });

    test('不是 JSON / null 返回 null', () {
      expect(parseNavParams('nope'), isNull);
      expect(parseNavParams(null), isNull);
    });
  });

  group('NavParams.urlFor', () {
    test('index 是 0 基，其余参数与页面自己拼的一致', () {
      final String u = parseNavParams(kNavJson)!.urlFor(0);
      expect(
          u,
          startsWith(
              'https://mooc1-api.chaoxing.com/mooc-ans/work/phone/doHomeWork?'));
      expect(u, contains('courseId=251764121'));
      expect(u, contains('classId=119468703'));
      expect(u, contains('workId=59047151'));
      expect(u, contains('workAnswerId=55727797'));
      expect(u, contains('knowledgeid=0'));
      expect(u, contains('enc=acfde30158af8337333c6cb85f8b651d'));
      expect(u, contains('mooc=1'));
      expect(u, contains('&index=0&'));
      expect(u, endsWith('#INNER'));
    });

    test('不同题号只改 index', () {
      final NavParams p = parseNavParams(kNavJson)!;
      expect(p.urlFor(48), contains('&index=48&'));
      expect(p.urlFor(48).replaceAll('index=48', 'index=0'), p.urlFor(0));
    });
  });

  group('awaitIndexPage', () {
    test('老页面还在应答时不会误判', () async {
      int calls = 0;
      final SinglePageData? p = await awaitIndexPage(
        extract: () async {
          calls++;
          // 前两次是老页面（第 1 题），第三次才换成第 3 题。
          return calls < 3 ? pageJson(1, 3) : pageJson(3, 3);
        },
        want: 3,
        settle: Duration.zero,
        gap: Duration.zero,
        tries: 6,
      );
      expect(p?.current, 3);
      expect(calls, 3);
    });

    test('一直换不过去就超时返回 null', () async {
      final SinglePageData? p = await awaitIndexPage(
        extract: () async => pageJson(1, 3),
        want: 3,
        settle: Duration.zero,
        gap: Duration.zero,
        tries: 3,
      );
      expect(p, isNull);
    });

    test('提取返回 null（跳转中）不炸，继续轮询', () async {
      int calls = 0;
      final SinglePageData? p = await awaitIndexPage(
        extract: () async {
          calls++;
          return calls < 3 ? null : pageJson(2, 3);
        },
        want: 2,
        settle: Duration.zero,
        gap: Duration.zero,
        tries: 6,
      );
      expect(p?.current, 2);
    });

    test('停止信号一到立刻返回', () async {
      final RunStopSignal stop = RunStopSignal()..stop();
      final SinglePageData? p = await awaitIndexPage(
        extract: () async => pageJson(1, 3),
        want: 3,
        settle: Duration.zero,
        gap: Duration.zero,
        stop: () => stop.stopped,
      );
      expect(p, isNull);
    });
  });
}
