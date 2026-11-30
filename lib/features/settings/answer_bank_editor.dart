/// 题库（脚本源）配置编辑页（M7.2）：标准 answererWrapper 契约 + 一键导入 + 连通测试。
///
/// 令牌输入框只在这里出现，保存时直接写系统凭据库；界面只回显「已保存」，
/// 不回显任何片段（与 AI Key、云盘密码同一铁律）。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/application/answer_bank_client.dart';
import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_bank_import.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'answer_bank_import_dialog.dart';
import 'answer_bank_model.dart';

/// 打开编辑页；[profile] 为 null 表示新建。
Future<void> showAnswerBankEditor(BuildContext context,
    {AnswerBankProfile? profile,
    AnswerBankClient? client,
    bool asNew = false,
    String hint = ''}) {
  final AnswerBankModel model = context.read<AnswerBankModel>();
  final AnswerBankProfile draft = profile ??
      AnswerBankProfile(
        id: model.newId(),
        name: '新题库',
        url: '',
      );
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (BuildContext _) => _BankEditorPage(
      draft: draft,
      isNew: profile == null || asNew,
      hint: hint,
      client: client ?? AnswerBankClient(),
    ),
  ));
}

class _BankEditorPage extends StatefulWidget {
  const _BankEditorPage({
    required this.draft,
    required this.isNew,
    required this.client,
    this.hint = '',
  });

  final AnswerBankProfile draft;
  final bool isNew;

  /// 从站点模板进来时的一句提示（令牌怎么放、契约要点），只在新建时显示。
  final String hint;
  final AnswerBankClient client;

  @override
  State<_BankEditorPage> createState() => _BankEditorPageState();
}

class _BankEditorPageState extends State<_BankEditorPage> {
  late AnswerBankProfile _p = widget.draft;
  late final TextEditingController _name =
      TextEditingController(text: widget.draft.name);
  late final TextEditingController _url =
      TextEditingController(text: widget.draft.url);
  late final TextEditingController _body =
      TextEditingController(text: widget.draft.bodyTemplate);
  late final TextEditingController _auth =
      TextEditingController(text: widget.draft.authHeader);
  late final TextEditingController _dataPath =
      TextEditingController(text: widget.draft.dataPath);
  late final TextEditingController _qField =
      TextEditingController(text: widget.draft.questionField);
  late final TextEditingController _aField =
      TextEditingController(text: widget.draft.answerField);
  late final TextEditingController _eField =
      TextEditingController(text: widget.draft.explanationField);
  final TextEditingController _token = TextEditingController();

  String _method = 'POST';
  bool _busy = false;
  bool _hasStoredToken = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    _method = widget.draft.method.toUpperCase() == 'GET' ? 'GET' : 'POST';
    _loadTokenState();
  }

  Future<void> _loadTokenState() async {
    final bool has =
        await context.read<AnswerBankModel>().hasToken(widget.draft.id);
    if (!mounted) return;
    setState(() => _hasStoredToken = has);
  }

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[
      _name, _url, _body, _auth, _dataPath, _qField, _aField, _eField, _token,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// 用当前表单值拼一份配置（保存与测试共用，避免两处各拼一遍）。
  AnswerBankProfile _current() => _p.copyWith(
        name: _name.text.trim().isEmpty ? '未命名题库' : _name.text.trim(),
        url: _url.text.trim(),
        method: _method,
        bodyTemplate: _body.text,
        authHeader: _auth.text.trim(),
        dataPath: _dataPath.text.trim().isEmpty ? 'data' : _dataPath.text.trim(),
        questionField:
            _qField.text.trim().isEmpty ? 'question' : _qField.text.trim(),
        answerField:
            _aField.text.trim().isEmpty ? 'answer' : _aField.text.trim(),
        explanationField: _eField.text.trim().isEmpty
            ? 'explanation'
            : _eField.text.trim(),
      );

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew ? '添加题库' : '题库配置'),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('bank-save'),
            onPressed: _busy ? null : _save,
            child: const Text('保存'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppDimens.s16),
        children: <Widget>[
          if (widget.hint.isNotEmpty) ...<Widget>[
            Container(
              key: const ValueKey<String>('bank-hint'),
              width: double.infinity,
              padding: const EdgeInsets.all(AppDimens.s12),
              decoration: BoxDecoration(
                color: colors.surfaceHigh,
                borderRadius: BorderRadius.circular(AppDimens.radiusMobile),
              ),
              child: Text(widget.hint,
                  style: AppTypography.meta
                      .copyWith(color: colors.textSecondary, height: 1.4)),
            ),
            const SizedBox(height: AppDimens.s12),
          ],
          _field('名称', _name, key: 'bank-name'),
          _field('题库地址（POST 到 /search 这类接口）', _url,
              key: 'bank-url', hint: 'https://example.com/search'),
          Row(
            children: <Widget>[
              Expanded(
                child: SegmentedButton<String>(
                  segments: const <ButtonSegment<String>>[
                    ButtonSegment<String>(value: 'POST', label: Text('POST')),
                    ButtonSegment<String>(value: 'GET', label: Text('GET')),
                  ],
                  selected: <String>{_method},
                  onSelectionChanged: (Set<String> s) =>
                      setState(() => _method = s.first),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimens.s12),
          Text('请求体模板（${r"${title}"} / ${r"${options}"} / ${r"${type}"} / ${r"${token}"} 会被替换）',
              style: AppTypography.meta.copyWith(color: colors.textSecondary)),
          const SizedBox(height: AppDimens.s4),
          TextField(
            key: const ValueKey<String>('bank-body'),
            controller: _body,
            maxLines: 6,
            style: AppTypography.meta,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
          const SizedBox(height: AppDimens.s12),
          _field('认证请求头名（留空不带令牌）', _auth, key: 'bank-auth'),
          TextField(
            key: const ValueKey<String>('bank-token'),
            controller: _token,
            obscureText: true,
            decoration: InputDecoration(
              labelText: '令牌',
              hintText: _hasStoredToken ? '已保存，留空则不改' : '可选',
            ),
          ),
          const SizedBox(height: AppDimens.s12),
          ExpansionTile(
            title: const Text('响应字段（非标准题库才需要改）'),
            children: <Widget>[
              _field('数据路径（答案在最外层填 .）', _dataPath, key: 'bank-data-path'),
              _field('题干字段', _qField, key: 'bank-q-field'),
              _field('答案字段', _aField, key: 'bank-a-field'),
              _field('解析字段', _eField, key: 'bank-e-field'),
            ],
          ),
          const SizedBox(height: AppDimens.s8),
          Wrap(
            spacing: AppDimens.s8,
            children: <Widget>[
              OutlinedButton(
                key: const ValueKey<String>('bank-test'),
                onPressed: _busy ? null : _test,
                child: const Text('测试连通'),
              ),
              TextButton(
                key: const ValueKey<String>('bank-import'),
                onPressed: _busy ? null : _importJson,
                child: const Text('粘贴配置 JSON 导入'),
              ),
            ],
          ),
          if (_note != null) ...<Widget>[
            const SizedBox(height: AppDimens.s8),
            Text(_note!,
                key: const ValueKey<String>('bank-note'),
                style: AppTypography.meta.copyWith(
                    color: colors.textSecondary, height: 1.4)),
          ],
          const SizedBox(height: AppDimens.s8),
          Text(
            '只按标准契约解析 JSON（{code, data:[{question, answer, explanation}]}）；'
            'answererWrapper 里的 handler 脚本不会被执行。令牌只存系统凭据库。',
            style:
                AppTypography.meta.copyWith(color: colors.textFaint, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _field(String label, TextEditingController c,
      {required String key, String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimens.s8),
      child: TextField(
        key: ValueKey<String>(key),
        controller: c,
        decoration: InputDecoration(labelText: label, hintText: hint),
      ),
    );
  }

  Future<String> _tokenForTest() async {
    final String typed = _token.text.trim();
    if (typed.isNotEmpty) return typed;
    return context.read<AnswerBankModel>().tokenOf(widget.draft.id);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final AnswerBankModel model = context.read<AnswerBankModel>();
    await model.upsert(_current());
    final String token = _token.text.trim();
    if (token.isNotEmpty) await model.setToken(widget.draft.id, token);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _test() async {
    setState(() {
      _busy = true;
      _note = '正在请求题库…';
    });
    final String token = await _tokenForTest();
    final BankSearchResult res = await widget.client.probe(_current(), token);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (res.hasError) {
        _note = '失败：${res.error}';
      } else if (res.isEmpty) {
        final String why = (res.notice ?? '').trim();
        // 题库明确回了「凭证为空 / 次数已用完」这类话：请求是通的，问题在配置或额度，
        // 把这句原话给用户看，比笼统的「没返回可用答案」有用。
        _note = why.isEmpty
            ? '连通了，但没返回可用答案（检查数据路径与答案字段）'
            : '题库回话「$why」——检查令牌、额度或数据路径';
      } else {
        final BankHit hit = res.hits.first;
        _note = '连通正常 · 返回 ${res.hits.length} 条\n'
            '示例：${hit.question.isEmpty ? '（无题干）' : hit.question} → ${hit.answer}';
      }
    });
  }

  Future<void> _importJson() async {
    final String? text = await showBankImportDialog(context);
    if (text == null || text.trim().isEmpty || !mounted) return;
    try {
      final BankImport imported = importAnswererWrapper(text, _current());
      setState(() {
        _p = imported.profile;
        _name.text = imported.profile.name;
        _url.text = imported.profile.url;
        _body.text = imported.profile.bodyTemplate;
        _auth.text = imported.profile.authHeader;
        _method = imported.profile.method.toUpperCase() == 'GET' ? 'GET' : 'POST';
        if (imported.token.isNotEmpty) _token.text = imported.token;
        _note = imported.warning.isEmpty
            ? '已导入：检查地址与请求体后点「测试连通」'
            : '已导入。注意：${imported.warning}';
      });
    } on FormatException catch (e) {
      setState(() => _note = '导入失败：${e.message}');
    }
  }
}
