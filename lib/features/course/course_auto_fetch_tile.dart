/// 课表设置页里的「自动更新课表」开关（默认关）。
///
/// 开关只管一件事：进入课表页时要不要用已保存的教务凭据后台拉一次课表页。
/// 不含定时任务——应用没打开时它不会动，这是主人 2026-12-08 定的边界。
library;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/import/jiaowu/jiaowu_session.dart';
import 'package:qingdan/theme/app_typography.dart';

class CourseAutoFetchTile extends StatefulWidget {
  const CourseAutoFetchTile({super.key});

  @override
  State<CourseAutoFetchTile> createState() => _CourseAutoFetchTileState();
}

class _CourseAutoFetchTileState extends State<CourseAutoFetchTile> {
  bool? _enabled;
  DateTime? _lastFetchAt;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    final bool enabled = await loadAutoFetchEnabled(prefs: p);
    final DateTime? at = await loadLastFetchAt(prefs: p);
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _lastFetchAt = at;
    });
  }

  Future<void> _toggle(bool value) async {
    setState(() => _enabled = value);
    await saveAutoFetchEnabled(value);
  }

  String get _subtitle {
    if (_enabled == false) {
      return '打开后进入课表页会在后台拉一次（至少间隔 6 小时）。'
          '需先在「从教务系统抓取」里登录一次。';
    }
    if (_lastFetchAt == null) {
      return '已打开，还没拉取过。进入课表页时试一次；'
          '没登录过就先去「从教务系统抓取」。';
    }
    final DateTime d = _lastFetchAt!.toLocal();
    final String two = d.minute.toString().padLeft(2, '0');
    return '已打开。上次拉取 ${d.month}-${d.day} '
        '${d.hour.toString().padLeft(2, '0')}:$two。'
        '只在进入课表页时请求，应用没打开时不动。';
  }

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      key: const ValueKey<String>('setup-auto-fetch'),
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      value: _enabled ?? false,
      onChanged: _enabled == null ? null : _toggle,
      title: const Text('自动更新课表'),
      subtitle: Text(_subtitle, style: AppTypography.meta),
    );
  }
}
