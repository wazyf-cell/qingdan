/// 进页自动开跑（M7.5 Q1）：只在「路由判定落地」之后自动开一次，
/// 取消预览 / 停止之后再进页面不再自己开。
///
/// 为什么分两层测：
/// 1. `shouldAutostart` 是纯函数，真值表直接钉住——这层是行为本身。
/// 2. 页面里「先判 `step != RouteStep.none` 就直接返回、不走自动开」的顺序
///    在单测里跑不起来（InAppWebView 是平台视图），所以用源码级断言盯住
///    调用点：自动开必须出现在路由判定之后，否则会在跳转途中对着旧页面提题。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/features/chaoxing/answer_autostart.dart';

bool _allow({
  bool enabled = true,
  bool autoStarted = false,
  bool running = false,
  bool walking = false,
  bool hasUrl = true,
}) =>
    shouldAutostart(
      enabled: enabled,
      autoStarted: autoStarted,
      running: running,
      walking: walking,
      hasUrl: hasUrl,
    );

void main() {
  group('shouldAutostart 真值表', () {
    test('条件齐备：允许自动开', () {
      expect(_allow(), isTrue);
    });

    test('编译期开关关掉：永不自动开', () {
      expect(_allow(enabled: false), isFalse);
    });

    test('已经自动开过一次：不再开（取消预览 / 停止后不复活）', () {
      expect(_allow(autoStarted: true), isFalse);
    });

    test('正在作答：不重复开', () {
      expect(_allow(running: true), isFalse);
    });

    test('正在逐题定位：不插一次开跑', () {
      expect(_allow(walking: true), isFalse);
    });

    test('没有可答题地址：只显示空态，不自动开', () {
      expect(_allow(hasUrl: false), isFalse);
    });

    test('多个条件同时不满足也只返回 false', () {
      expect(
        _allow(
            enabled: false,
            autoStarted: true,
            running: true,
            walking: true,
            hasUrl: false),
        isFalse,
      );
    });
  });

  group('页面的调用顺序（源码级）', () {
    late final String src;

    setUpAll(() {
      final File f =
          File('lib/features/chaoxing/chaoxing_answer_page.dart');
      expect(f.existsSync(), isTrue, reason: '页面文件路径变了要同步改断言');
      src = f.readAsStringSync();
    });

    test('自动开在路由判定之后：换页分支先 return', () {
      final int routeGate = src.indexOf('step != RouteStep.none');
      final int autostart = src.indexOf('_scheduleAutostart();');
      expect(routeGate, greaterThanOrEqualTo(0));
      expect(autostart, greaterThan(routeGate),
          reason: '自动开跑必须排在「还要换页就 return」之后');
    });

    test('自动开只走 shouldAutostart 一个判定（不另写一套条件）', () {
      expect(src.contains('shouldAutostart('), isTrue);
      // 旧写法（`!_autoStarted` 直接写在页面里）如果在，说明有两套口径。
      expect(src.contains('if (!kAnswerAutostart || _autoStarted'), isFalse);
    });

    test('进页自动开只触发一次：置位在 postFrame 之前', () {
      final int flag = src.indexOf('_autoStarted = true;');
      final int post = src.indexOf('addPostFrameCallback');
      expect(flag, greaterThanOrEqualTo(0));
      expect(post, greaterThan(flag),
          reason: '先置位再排队：重复的 loadStop 不该排队出两次 start');
    });

    test('编译期开关默认开，可用 answerAutostart=0 关掉', () {
      expect(src.contains('bool.fromEnvironment(\'answerAutostart\''), isTrue);
      expect(src.contains('defaultValue: true'), isTrue);
    });
  });
}
