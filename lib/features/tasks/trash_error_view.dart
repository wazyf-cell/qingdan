import 'package:flutter/material.dart';

import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';

/// 回收站的读/写失败态：说清是失败、给一个「重试」。
///
/// 从 trash_pane.dart 拆出（该文件加失败处理后就顶到 300 行上限）。
/// 空态与失败态必须长得不一样：否则「读不到」会被误读成「数据没了」。
class TrashErrorView extends StatelessWidget {
  const TrashErrorView({
    required this.message,
    required this.onRetry,
    super.key,
  });

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(message,
              key: const ValueKey<String>('trash-error'),
              style: TextStyle(fontSize: 13, color: colors.textFaint)),
          const SizedBox(height: AppDimens.s8),
          TextButton(
            key: const ValueKey<String>('trash-retry'),
            onPressed: () => onRetry(),
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }
}
