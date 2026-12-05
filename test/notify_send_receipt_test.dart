// 通知「真弹」的回归钉子（v1.0.20）。
//
// 1.0.19 的病根：`show()` 不抛异常就报成功。真机上权限被拒、应用级 importance=NONE、
// 通道没建，三种情况插件都**静默成功**，UI 报「已发送」，通知栏空无一物。
//
// 本文件钉三件事：
//  - 发前诊断有拦截层时**根本不发**（发出去也会被系统丢掉）；
//  - 发后回执里读不到这条 id 时**不许**报成功；
//  - 读不到系统状态（非 Android / 通道没注册）时回 unverified，也不许当成功。
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/notify/notification_diagnostics.dart';
import 'package:qingdan/notify/notification_service.dart';
import 'package:qingdan/notify/notify_send_result.dart';

import 'notify_section_harness.dart';

/// 假的系统诊断通道：按调用顺序回放预设的诊断 Map。
///
/// 每次 `notificationDiagnostics` 调用取下一个；用完之后一直返回最后一个
/// （模拟「发完还是那个状态」）。
class FakeDiagnostics {
  FakeDiagnostics(this.states);

  final List<Map<String, Object?>> states;
  int calls = 0;

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('qingdan/system'),
            (MethodCall call) async {
      if (call.method != 'notificationDiagnostics') return null;
      final Map<String, Object?> s =
          states[calls < states.length ? calls : states.length - 1];
      calls++;
      return s;
    });
  }

  static void clear() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('qingdan/system'), null);
  }

  /// 一切正常：权限给了、应用级 IMPORTANCE_DEFAULT(3)、通道 IMPORTANCE_HIGH(4)。
  static Map<String, Object?> healthy({List<int> active = const <int>[]}) =>
      <String, Object?>{
        'granted': true,
        'appImportance': 3,
        'channelExists': true,
        'channelImportance': 4,
        'batteryWhitelisted': true,
        'activeIds': active,
      };

  /// Redmi 上抓到的真实状态：权限被拒 + 应用级 NONE + 通道不存在。
  static Map<String, Object?> blocked() => <String, Object?>{
        'granted': false,
        'appImportance': 0,
        'channelExists': false,
        'channelImportance': -1,
        'batteryWhitelisted': false,
        'activeIds': <int>[],
      };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ShowSink sink;
  late NotificationService service;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    sink = ShowSink();
    // receiptDelay: Duration.zero —— 不让测试真的等 300ms。
    service = NotificationService(
        sink: sink, supported: () => true, receiptDelay: Duration.zero);
  });

  tearDown(() {
    FakeDiagnostics.clear();
    debugDefaultTargetPlatformOverride = null;
  });

  group('发前诊断：有一层在拦就根本不发', () {
    test('权限被拒 + 应用级 NONE + 通道不存在 → blocked，插件一次都没被调', () async {
      FakeDiagnostics(<Map<String, Object?>>[FakeDiagnostics.blocked()]).install();
      final NotifySendResult r = await service.showNow(title: 't', body: 'b');
      expect(r.outcome, NotifySendOutcome.blocked);
      expect(sink.shown, isEmpty, reason: '发出去也会被系统静默丢掉，那是自欺');
      expect(r.message, contains('应用没有通知权限'));
      expect(r.message, contains('通知总开关也关着'));
    });

    test('只有应用级被关（权限给了）→ blocked，原因点名应用级', () async {
      FakeDiagnostics(<Map<String, Object?>>[
        <String, Object?>{
          'granted': true,
          'appImportance': 0,
          'channelExists': true,
          'channelImportance': 4,
          'batteryWhitelisted': true,
          'activeIds': <int>[],
        }
      ]).install();
      final NotifySendResult r = await service.showNow(title: 't', body: 'b');
      expect(r.outcome, NotifySendOutcome.blocked);
      expect(r.message, contains('通知总开关被关闭'));
      expect(r.message, isNot(contains('没有通知权限')));
      expect(sink.shown, isEmpty);
    });

    test('通道被单独关（importance=0）→ blocked，原因指向通道', () async {
      FakeDiagnostics(<Map<String, Object?>>[
        <String, Object?>{
          'granted': true,
          'appImportance': 3,
          'channelExists': true,
          'channelImportance': 0,
          'batteryWhitelisted': true,
          'activeIds': <int>[],
        }
      ]).install();
      final NotifySendResult r = await service.showNow(title: 't', body: 'b');
      expect(r.outcome, NotifySendOutcome.blocked);
      expect(r.message, contains('被单独关闭'));
      expect(sink.shown, isEmpty);
    });
  });

  group('发后回执：读不到这条 id 就不算成功', () {
    test('正常路径 → shown，且发前发后各读一次诊断', () async {
      final FakeDiagnostics d = FakeDiagnostics(<Map<String, Object?>>[
        FakeDiagnostics.healthy(),
        FakeDiagnostics.healthy(active: <int>[kTestNotificationId]),
      ])
        ..install();
      final NotifySendResult r = await service.showNow(title: 't', body: 'b');
      expect(r.outcome, NotifySendOutcome.shown);
      expect(r.shown, isTrue);
      expect(sink.shown, hasLength(1), reason: '真的调了一次 show');
      expect(d.calls, 2, reason: '发前一次、发后一次');
      expect(r.before?.blocked, isFalse);
      expect(r.after?.hasActive(kTestNotificationId), isTrue);
    });

    test('发了但回执里没有这条 id → failed，不许报已发送', () async {
      FakeDiagnostics(<Map<String, Object?>>[
        FakeDiagnostics.healthy(),
        FakeDiagnostics.healthy(active: <int>[]), // 系统丢了
      ]).install();
      final NotifySendResult r = await service.showNow(title: 't', body: 'b');
      expect(r.outcome, NotifySendOutcome.failed);
      expect(r.shown, isFalse);
      expect(sink.shown, hasLength(1), reason: '确实交出去了');
      expect(r.message, contains('读不到这条'));
    });

    test('回执里只有别的 id（比如真提醒）也不算这条成功', () async {
      FakeDiagnostics(<Map<String, Object?>>[
        FakeDiagnostics.healthy(),
        FakeDiagnostics.healthy(active: <int>[0, 1, 2]),
      ]).install();
      final NotifySendResult r = await service.showNow(title: 't', body: 'b');
      expect(r.outcome, NotifySendOutcome.failed);
    });

    test('插件抛异常 → failed，带上异常类型', () async {
      FakeDiagnostics(<Map<String, Object?>>[FakeDiagnostics.healthy()]).install();
      sink.failShow = true;
      final NotifySendResult r = await service.showNow(title: 't', body: 'b');
      expect(r.outcome, NotifySendOutcome.failed);
      expect(r.message, contains('StateError'));
    });
  });

  group('读不到系统状态时不许当成功', () {
    test('非 Android → unverified（不是 shown）', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final NotificationService win = NotificationService(
          sink: sink, supported: () => true, receiptDelay: Duration.zero);
      final NotifySendResult r = await win.showNow(title: 't', body: 'b');
      expect(r.outcome, NotifySendOutcome.unverified);
      expect(r.shown, isFalse);
      expect(r.message, contains('读不到通知栏回执'));
    });

    test('原生通道返回 null（旧 APK / 未注册）→ unverified', () async {
      // 不装 FakeDiagnostics：通道没有 handler，invokeMethod 抛 MissingPluginException。
      final NotifySendResult r = await service.showNow(title: 't', body: 'b');
      expect(r.outcome, NotifySendOutcome.unverified);
      expect(r.shown, isFalse);
      expect(sink.shown, hasLength(1), reason: '仍然发了一次，只是确认不了');
    });

    test('平台不支持 → unsupported，一个插件方法都不调', () async {
      final NotificationService off =
          NotificationService(sink: sink, supported: () => false);
      final NotifySendResult r = await off.showNow(title: 't', body: 'b');
      expect(r.outcome, NotifySendOutcome.unsupported);
      expect(sink.shown, isEmpty);
    });

    test('sink 不实现 NotificationShower → failed，不是假成功', () async {
      final NotificationService noShow = NotificationService(
          sink: FakeNotifySink(), supported: () => true, receiptDelay: Duration.zero);
      FakeDiagnostics(<Map<String, Object?>>[FakeDiagnostics.healthy()]).install();
      final NotifySendResult r = await noShow.showNow(title: 't', body: 'b');
      expect(r.outcome, NotifySendOutcome.failed);
      expect(r.message, contains('未装配'));
    });
  });

  group('诊断解析', () {
    test('四层各自可独立判定', () {
      const NotifyDiagnostics d = NotifyDiagnostics(
        granted: true,
        appImportance: 3,
        channelExists: true,
        channelImportance: 0,
        batteryWhitelisted: true,
        activeIds: <int>[],
      );
      expect(d.blockers, <NotifyBlocker>[NotifyBlocker.channel]);
      expect(d.blocked, isTrue);
      expect(d.reason, contains('被单独关闭'));
    });

    test('全正常时 blocked=false、reason 为空', () {
      final NotifyDiagnostics d = NotifyDiagnostics.fromMap(
          FakeDiagnostics.healthy(active: <int>[9001]))!;
      expect(d.blocked, isFalse);
      expect(d.reason, isEmpty);
      expect(d.hasActive(9001), isTrue);
    });

    test('形状不对（旧 APK）→ fromMap 返回 null，不抛', () {
      expect(NotifyDiagnostics.fromMap(<String, Object?>{'granted': 'yes'}), isNull);
      expect(NotifyDiagnostics.fromMap('not a map'), isNull);
      expect(NotifyDiagnostics.fromMap(null), isNull);
    });

    test('activeIds 里混进非 int 时被过滤，不炸', () {
      final NotifyDiagnostics d = NotifyDiagnostics.fromMap(<String, Object?>{
        'granted': true,
        'appImportance': 3,
        'channelExists': true,
        'channelImportance': 4,
        'batteryWhitelisted': true,
        'activeIds': <Object?>[1, 'x', null, 9001],
      })!;
      expect(d.activeIds, <int>[1, 9001]);
    });
  });
}
