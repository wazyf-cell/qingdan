/// 设置 · 截屏搜题（Android 专属）。
///
/// 这是一条**与答题页并列**的入口，不是答题页的替代：答题页从 WebView 的 DOM
/// 里拿题、算完再填回去；截屏搜题只看屏幕像素——所以它能在学习通官方 App、
/// 别的网课软件、PDF 阅读器里用，也能处理只有图片没有文字的题。
///
/// 它**不点、不填、不提交**：只把答案显示在一张悬浮卡片上，看不看、抄不抄由用户。
/// 这个边界写在界面上，不靠用户猜。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import '../screen_qa/screen_qa_channel.dart';
import 'answer_profiles_model.dart';

class ScreenQaSection extends StatefulWidget {
  const ScreenQaSection({super.key, this.showTitle = true});

  final bool showTitle;

  @override
  State<ScreenQaSection> createState() => _ScreenQaSectionState();
}

class _ScreenQaSectionState extends State<ScreenQaSection>
    with WidgetsBindingObserver {
  bool _running = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 通知栏里点「停止」不会经过这个页面，回到前台时重新问一次真实状态。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final bool on = await ScreenQaChannel.isRunning();
    if (!mounted) return;
    setState(() => _running = on);
  }

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (_running) {
        await ScreenQaChannel.stop();
        if (!mounted) return;
        setState(() => _running = false);
      } else {
        final bool ok = await ScreenQaChannel.start();
        if (!mounted) return;
        setState(() => _running = ok);
        if (!ok) {
          _toast('没有启动：悬浮窗或截屏授权被拒绝了');
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String text) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final AnswerProfilesModel profiles = context.watch<AnswerProfilesModel>();
    final String activeName = profiles.active?.name ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (widget.showTitle) ...<Widget>[
          Text('截屏搜题',
              style:
                  AppTypography.panelTitle.copyWith(color: colors.textPrimary)),
          const SizedBox(height: AppDimens.s8),
        ],
        if (!ScreenQaChannel.supported)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimens.s8),
            child: Text(
              '这一项只在 Android 上用：它靠系统的截屏授权与悬浮窗，Windows 没有对应能力。'
              '桌面上仍然可以用答题页。',
              key: const ValueKey<String>('screen-qa-unsupported'),
              style: AppTypography.meta
                  .copyWith(color: colors.textSecondary, height: 1.5),
            ),
          )
        else ...<Widget>[
          Text(
            '打开后屏幕上会出现一个「题」字小球。切到任意 App（学习通官方客户端也行），'
            '遇到题就点一下小球：截一张屏、用当前生效的 AI 配置答题，答案显示在一张'
            '悬浮卡片上。不点击选项、不填写、不提交。',
            key: const ValueKey<String>('screen-qa-intro'),
            style: AppTypography.meta
                .copyWith(color: colors.textSecondary, height: 1.5),
          ),
          const SizedBox(height: AppDimens.s8),
          Text(
            activeName.isEmpty
                ? '当前没有生效的 AI 配置：先去「AI 答题」里加一份并设为生效，否则点了小球只会提示配置缺失。'
                : '当前生效的 AI 配置：$activeName。截图会直接发到这份配置对应的服务商。',
            key: const ValueKey<String>('screen-qa-profile'),
            style: AppTypography.meta.copyWith(
              color: activeName.isEmpty ? colors.priorityMedium : colors.textFaint,
              height: 1.5,
            ),
          ),
          const SizedBox(height: AppDimens.s8),
          Row(
            children: <Widget>[
              FilledButton.tonalIcon(
                key: const ValueKey<String>('screen-qa-toggle'),
                onPressed: _busy ? null : _toggle,
                icon: Icon(_running ? Icons.stop_circle_outlined : Icons.play_circle_outline,
                    size: 20),
                label: Text(_running ? '关闭悬浮球' : '启动悬浮球'),
              ),
              const SizedBox(width: AppDimens.s12),
              if (_running)
                Text('运行中',
                    key: const ValueKey<String>('screen-qa-running'),
                    style: AppTypography.meta.copyWith(color: colors.success)),
            ],
          ),
          const SizedBox(height: AppDimens.s8),
          Text(
            '要两项系统授权：显示在其他应用上层、截屏。每次启动都要重新确认一次截屏'
            '（Android 14 起的系统规定），拒绝任何一项都不会启动。截屏对话框里要选'
            '「共享整个屏幕」——选「共享一个应用」只会截到那一个 App。通知栏里有一条'
            '「运行中」，从那里也能关。',
            key: const ValueKey<String>('screen-qa-permissions'),
            style: AppTypography.meta
                .copyWith(color: colors.textFaint, height: 1.5),
          ),
        ],
      ],
    );
  }
}
