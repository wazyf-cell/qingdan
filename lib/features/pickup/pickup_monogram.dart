/// 站点单字方块：来源包用首字代替各家 logo，这里同样不拷第三方图标资源。
///
/// 弹层、整页与设置页三处都画同一个方块，抽出来避免三份 36dp 容器各自漂。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/domain/pickup_sites.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

class PickupMonogram extends StatelessWidget {
  const PickupMonogram({super.key, required this.site, this.size = 36});

  final PickupSite site;

  /// 边长。弹层用 36，设置页的紧凑行用 32。
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Color(site.color),
        borderRadius: BorderRadius.circular(AppDimens.s8),
      ),
      child: Text(
        site.monogram,
        style: AppTypography.meta.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
