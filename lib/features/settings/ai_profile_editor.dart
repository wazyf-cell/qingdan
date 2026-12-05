/// AI 配置编辑页（M7.1）：名称 / 协议 / 地址 / 模型 / Key + 两个真实测试。
///
/// Key 输入框**只在此处出现**；保存时直接写系统凭据库，界面回显只给「已保存」这类状态，不回显任何片段（与云盘密码同一铁律）。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_base_url.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'answer_profiles_model.dart';
import 'answer_test_image.dart';

/// 打开编辑页；[profile] 为 null 表示新建。
Future<void> showAiProfileEditor(BuildContext context,
    {AiProfile? profile, AiAnswerClient? client}) {
  final AnswerProfilesModel model = context.read<AnswerProfilesModel>();
  final AiProfile draft = profile ??
      AiProfile(
          id: model.newId(),
          name: '新配置',
          protocol: AiProtocol.openai,
          model: '');
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (BuildContext _) => _AiProfileEditorPage(
      draft: draft,
      isNew: profile == null,
      client: client ?? AiAnswerClient(),
    ),
  ));
}

class _AiProfileEditorPage extends StatefulWidget {
  const _AiProfileEditorPage({
    required this.draft,
    required this.isNew,
    required this.client,
  });

  final AiProfile draft;
  final bool isNew;
  final AiAnswerClient client;

  @override
  State<_AiProfileEditorPage> createState() => _AiProfileEditorPageState();
}

class _AiProfileEditorPageState extends State<_AiProfileEditorPage> {
  late AiProfile _profile = widget.draft;
  late final TextEditingController _name =
      TextEditingController(text: widget.draft.name);
  late final TextEditingController _base =
      TextEditingController(text: widget.draft.baseUrl);
  late final TextEditingController _model =
      TextEditingController(text: widget.draft.model);
  final TextEditingController _key = TextEditingController();
  bool _keySaved = false;
  bool _busy = false;
  String? _connResult;
  String? _visionResult;
  @override
  void initState() {
    super.initState();
    _base.addListener(_refresh);
    _model.addListener(_refresh);
    _loadKeyState();
  }

  /// 地址 / 模型改动时刷新「实际请求」预览与行内校验。
  void _refresh() {
    if (mounted) setState(() {});
  }

  String _previewUrl() => requestUrlFor(_profile.protocol, _base.text, _model.text.trim().isEmpty ? '{model}' : _model.text.trim());

  String? _baseError() {
    final String text = _base.text.trim();
    if (text.isEmpty) return null;
    final Uri? uri = Uri.tryParse(text);
    final bool ok = uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
    return ok ? null : '请填写以 http:// 或 https:// 开头的地址';
  }

  Future<void> _loadKeyState() async {
    final bool has = await context.read<AnswerProfilesModel>().hasKey(widget.draft.id);
    if (mounted) setState(() => _keySaved = has);
  }

  @override
  void dispose() {
    _name.dispose();
    _base.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  /// 优先用本次输入的 Key；留空则回落到已保存的那份。
  Future<String> _effectiveKey() async {
    final String typed = _key.text.trim();
    if (typed.isNotEmpty) return typed;
    return context.read<AnswerProfilesModel>().keyOf(widget.draft.id);
  }

  AiProfile _snapshot() => _profile.copyWith(
        name: _name.text.trim().isEmpty ? '未命名' : _name.text.trim(),
        baseUrl: _base.text.trim(),
        model: _model.text.trim(),
      );

  Future<void> _save() async {
    final AnswerProfilesModel model = context.read<AnswerProfilesModel>();
    final AiProfile next = _snapshot();
    await model.upsert(next);
    final String key = _key.text.trim();
    if (key.isNotEmpty) await model.setKey(next.id, key);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _testConnectivity() async {
    setState(() { _busy = true; _connResult = '测试中…'; });
    final ConnectivityResult r = await widget.client
        .testConnectivity(_snapshot(), await _effectiveKey());
    if (!mounted) return;
    setState(() {
      _busy = false;
      _connResult = r.ok
          ? '${r.message} · ${r.elapsed.inMilliseconds}ms · ${r.model}'
          : r.message;
    });
  }

  Future<void> _testVision() async {
    setState(() { _busy = true; _visionResult = '测试中…'; });
    final VisionResult r = await widget.client
        .testVision(_snapshot(), await _effectiveKey(), kVisionTestImageDataUrl);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _visionResult = r.ok
          ? '${r.message}（测试图是数字 $kVisionTestExpected）'
          : r.message;
    });
  }

  Future<void> _fetchModels() async {
    setState(() => _busy = true);
    try {
      final List<String> models = await widget.client.listModels(_snapshot(), await _effectiveKey());
      if (!mounted) return;
      setState(() => _busy = false);
      if (models.isEmpty) {
        _toast('没有拉到模型，请手动填写');
        return;
      }
      final String? picked = await showDialog<String>(
        context: context,
        builder: (BuildContext ctx) => SimpleDialog(
          title: const Text('选择模型'),
          children: <Widget>[
            for (final String m in models)
              SimpleDialogOption(
                  onPressed: () => Navigator.of(ctx).pop(m), child: Text(m)),
          ],
        ),
      );
      if (picked != null && mounted) setState(() => _model.text = picked);
    } on AiAnswerException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(e.message);
    }
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew ? '新建 AI 配置' : '编辑 AI 配置'),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('ai-edit-save'),
            onPressed: _busy ? null : _save,
            child: const Text('保存'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppDimens.s16),
        children: <Widget>[
          TextField(
            key: const ValueKey<String>('ai-edit-name'),
            controller: _name,
            decoration: const InputDecoration(labelText: '名称'),
          ),
          const SizedBox(height: AppDimens.s12),
          DropdownButtonFormField<AiProtocol>(
            key: const ValueKey<String>('ai-edit-protocol'),
            initialValue: _profile.protocol,
            decoration: const InputDecoration(labelText: '协议'),
            items: <DropdownMenuItem<AiProtocol>>[
              for (final AiProtocol p in AiProtocol.values)
                DropdownMenuItem<AiProtocol>(value: p, child: Text(p.label)),
            ],
            onChanged: (AiProtocol? p) { if (p != null) setState(() => _profile = _profile.copyWith(protocol: p)); },
          ),
          const SizedBox(height: AppDimens.s12),
          TextField(
            key: const ValueKey<String>('ai-edit-base'),
            controller: _base,
            decoration: InputDecoration(
              labelText: '接口地址（留空用默认）',
              hintText: AiProfile.defaultBaseUrl(_profile.protocol),
              errorText: _baseError(),
            ),
          ),
          const SizedBox(height: AppDimens.s4),
          Text(
            '实际请求：${_previewUrl()}',
            key: const ValueKey<String>('ai-edit-url-preview'),
            style: AppTypography.meta.copyWith(color: colors.textFaint),
          ),
          const SizedBox(height: AppDimens.s12),
          TextField(
            key: const ValueKey<String>('ai-edit-key'),
            controller: _key,
            obscureText: true,
            decoration: InputDecoration(
              labelText: 'Key',
              hintText: _keySaved ? '已保存，留空不修改' : '粘贴 API Key',
            ),
          ),
          const SizedBox(height: AppDimens.s12),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('ai-edit-model'),
                  controller: _model,
                  decoration: const InputDecoration(labelText: '模型'),
                ),
              ),
              const SizedBox(width: AppDimens.s8),
              OutlinedButton(
                key: const ValueKey<String>('ai-fetch-models'),
                onPressed: _busy ? null : _fetchModels,
                child: const Text('拉取'),
              ),
            ],
          ),
          const SizedBox(height: AppDimens.s16),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey<String>('ai-test-conn'),
                  onPressed: _busy ? null : _testConnectivity,
                  child: const Text('测试连通'),
                ),
              ),
              const SizedBox(width: AppDimens.s8),
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey<String>('ai-test-vision'),
                  onPressed: _busy ? null : _testVision,
                  child: const Text('测试图片识别'),
                ),
              ),
            ],
          ),
          if (_connResult != null) _resultLine(colors, _connResult!),
          if (_visionResult != null) _resultLine(colors, _visionResult!),
          const SizedBox(height: AppDimens.s16),
          Text(
            '两个测试都是真实请求。Key 保存在系统凭据库，不写入数据库、不进日志。',
            style: AppTypography.meta.copyWith(color: colors.textFaint),
          ),
        ],
      ),
    );
  }

  Widget _resultLine(AppColors colors, String text) => Padding(
        padding: const EdgeInsets.only(top: AppDimens.s8),
        child: Text(text,
            key: ValueKey<String>('ai-result-$text'),
            style: AppTypography.meta.copyWith(color: colors.textSecondary)),
      );
}
