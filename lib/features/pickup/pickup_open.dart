/// 取件入口的「打开」动作：弹层与整页共用这一份。
///
/// 抽出来是因为两处都是同一件事——按当前策略逐条试，第一条成功就停；全失败时
/// 把网页地址给用户，不假装打开了。「仅深链」失败是设计上的安静，不弹错误。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/domain/pickup_route.dart';
import 'package:qingdan/domain/pickup_sites.dart';
import 'package:qingdan/platform/pickup_launcher.dart';
import 'package:qingdan/platform/system_intents.dart';

/// 依次尝试 [pickupOpenSteps] 给出的每一步，成功返回 true。
///
/// [onOpened] 在成功时调用（弹层用它关面板，整页不需要做任何事）。
Future<void> openPickupSite(
  BuildContext context,
  PickupSite site,
  PickupRouteMode mode, {
  VoidCallback? onOpened,
}) async {
  for (final PickupOpenStep step in pickupOpenSteps(site, mode)) {
    final bool ok = switch (step.kind) {
      PickupStepKind.deepLink => await PickupLauncher.openUrl(step.value),
      PickupStepKind.launchApp => await PickupLauncher.launchPackage(step.value),
      // 网页这一步复用既有通道：它只放行 http/https，正好是这里要的。
      PickupStepKind.web => await SystemIntents.openUrl(step.value),
    };
    if (ok) {
      onOpened?.call();
      return;
    }
  }
  if (!context.mounted) return;
  // 「仅深链」失败是设计上的安静，不该弹错误；只有会兜底到网页的两档才提示。
  if (mode == PickupRouteMode.deepLinkOnly) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('没打开。可以自己访问 ${site.web}')),
  );
}
