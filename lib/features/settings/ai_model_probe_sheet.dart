/// 模型测试面板：拉取模型、逐个探测、24h 缓存。
///
/// 从 `ai_answer_section.dart` 拆出，避免单文件超过 300 行。
/// 打开时只自动测当前选中模型；「全部测一遍 / 测勾选」按并发上限 2 推进。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/ai_model_probe.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'answer_profiles_model.dart';

class AiModelProbeSheet extends StatefulWidget {
  const AiModelProbeSheet({
    super.key,
    required this.profile,
    required this.profiles,
  });

  final AiProfile profile;
  final AnswerProfilesModel profiles;

  @override
  State<AiModelProbeSheet> createState() => _AiModelProbeSheetState();
}

class _AiModelProbeSheetState extends State<AiModelProbeSheet> {
  final AiAnswerClient _client = AiAnswerClient();
  final AiTransport _transport = IoAiTransport();
  final Map<String, ModelProbeResult> _results = <String, ModelProbeResult>{};
  final Set<String> _checked = <String>{};
  List<String> _models = const <String>[];
  SharedPreferences? _prefs;
  String? _error;
  bool _loading = true;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    _prefs = await SharedPreferences.getInstance();
    final String current = widget.profile.model.trim();
    if (current.isNotEmpty) _checked.add(current);
    final String key = await widget.profiles.keyOf(widget.profile.id);
    List<String> models = <String>[];
    try {
      models = await _client.listModels(widget.profile, key);
    } on AiAnswerException catch (e) {
      _error = e.message;
    } catch (e) {
      _error = '拉取模型失败：$e';
    }
    if (current.isNotEmpty && !models.contains(current)) {
      models.insert(0, current);
    }
    if (!mounted) return;
    setState(() {
      _models = models;
      _results.addAll(_readCache(models));
      _loading = false;
    });
    if (current.isNotEmpty && !_results.containsKey(current)) {
      await _run(<String>[current]);
    }
  }

  Map<String, ModelProbeResult> _readCache(List<String> models) {
    final SharedPreferences? prefs = _prefs;
    final Map<String, ModelProbeResult> cached = <String, ModelProbeResult>{};
    if (prefs == null) return cached;
    final DateTime now = DateTime.now();
    for (final String m in models) {
      final String? raw = prefs.getString(probeCacheKey(widget.profile.id, m));
      if (raw == null) continue;
      final ModelProbeResult? r = decodeProbeCache(raw, now: now);
      if (r != null) cached[m] = r;
    }
    return cached;
  }

  Future<void> _run(List<String> targets) async {
    if (_running || targets.isEmpty) return;
    final List<String> queue = targets.toList();
    setState(() => _running = true);
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final String model = queue.removeAt(0);
        final ModelProbeResult r = await _probe(model);
        if (!mounted) return;
        setState(() => _results[model] = r);
        final SharedPreferences? prefs = _prefs;
        if (prefs != null) {
          await prefs.setString(probeCacheKey(widget.profile.id, model),
              encodeProbeCache(r, DateTime.now()));
        }
      }
    }

    try {
      await Future.wait(<Future<void>>[worker(), worker()]);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<ModelProbeResult> _probe(String model) async {
    final AiProfile p = widget.profile.copyWith(model: model);
    final String key = await widget.profiles.keyOf(widget.profile.id);
    try {
      final AiHttpReply chat = await _transport.send(
          buildChatRequest(chatProbeRequest(p, key)),
          timeout: const Duration(seconds: 30));
      final ModelProbeResult c =
          evaluateChatReply(p.protocol, chat.statusCode, chat.body);
      if (!c.chatOk) return c;
      final AiHttpReply vis = await _transport.send(
          buildChatRequest(visionProbeRequest(p, key)),
          timeout: const Duration(seconds: 30));
      final ModelProbeResult v =
          evaluateVisionReply(p.protocol, vis.statusCode, vis.body);
      return v.status == ModelProbeStatus.visionOk
          ? v
          : ModelProbeResult(ModelProbeStatus.chatOk, v.reason);
    } on TimeoutException {
      return const ModelProbeResult(ModelProbeStatus.unavailable, '请求超时');
    } on SocketException {
      return const ModelProbeResult(ModelProbeStatus.unavailable, '网络不可达');
    } catch (e) {
      return ModelProbeResult(ModelProbeStatus.unavailable, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.62,
        child: Column(children: <Widget>[
          ListTile(
            title: Text('模型测试 · ${widget.profile.name}'),
            subtitle:
                Text('默认只测当前模型；勾选后可批量', style: AppTypography.meta),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppDimens.s16),
              child: Text(_error!,
                  style: AppTypography.meta.copyWith(color: colors.overdue)),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _models.isEmpty
                    ? Center(
                        child: Text('没有可用模型，先回编辑页拉取或手填',
                            style: AppTypography.meta
                                .copyWith(color: colors.textSecondary)))
                    : ListView(children: <Widget>[
                        for (final String m in _models) _row(colors, m),
                      ]),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(AppDimens.s8),
            child: Row(children: <Widget>[
              TextButton(
                onPressed: _running || _checked.isEmpty
                    ? null
                    : () => _run(_checked.toList()),
                child: const Text('测勾选'),
              ),
              const SizedBox(width: AppDimens.s8),
              FilledButton(
                key: const ValueKey<String>('ai-probe-all'),
                onPressed:
                    _running || _models.isEmpty ? null : () => _run(_models),
                child: Text(_running ? '测试中…' : '全部测一遍'),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _row(AppColors colors, String model) {
    final ModelProbeResult r = _results[model] ?? ModelProbeResult.untested;
    final (String label, Color color) = switch (r.status) {
      ModelProbeStatus.untested => ('未测', colors.textFaint),
      ModelProbeStatus.chatOk => ('可聊天', colors.success),
      ModelProbeStatus.visionOk => ('可看图', colors.success),
      ModelProbeStatus.unavailable => ('不可用', colors.overdue),
    };
    return CheckboxListTile(
      key: ValueKey<String>('ai-probe-row-$model'),
      dense: true,
      value: _checked.contains(model),
      onChanged: _running
          ? null
          : (bool? on) => setState(() {
                if (on == true) {
                  _checked.add(model);
                } else {
                  _checked.remove(model);
                }
              }),
      title: Text(model),
      subtitle: r.reason.isEmpty
          ? null
          : Text(r.reason,
              style: AppTypography.meta.copyWith(color: colors.textSecondary)),
      secondary: Text(label, style: AppTypography.meta.copyWith(color: color)),
    );
  }
}
