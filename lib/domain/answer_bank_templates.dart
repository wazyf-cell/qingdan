/// 题库站点与模板的模型：设置页「常见题库网站」用它把用户送到站点，
/// 并把「能一键预填」的那几家直接填好。
///
/// 模板里的地址与字段路径来自 `相关来源或素材/tikuAdapter-main.zip` 的
/// `internal/search/*.go`（2026-09-20 版逐个核过），以及
/// `相关来源或素材/一些脚本/3.txt` 的 `answerApi` 实现。
library;

import 'answer_bank.dart';

/// 一个题库站点的入口信息。
class BankSite {
  const BankSite({
    required this.name,
    required this.url,
    required this.note,
    this.kind = BankSiteKind.webSearch,
    this.template,
  });

  final String name;
  final String url;

  /// 一句话说明：这站是什么、怎么把答案接进本应用。
  final String note;

  /// 这一站怎么接进来。
  final BankSiteKind kind;

  /// 有公开契约的站点给出可一键预填的模板；没有就是 null。
  final BankTemplate? template;

  /// 站点能产出 answererWrapper JSON（可用「导入 JSON」直接粘进来）。
  bool get jsonImport => kind == BankSiteKind.jsonConfig;
}

/// 接进来的三种方式，决定设置页弹层里的分组。
enum BankSiteKind {
  /// 站内能复制一整份 answererWrapper 配置，粘进「导入 JSON」即可。
  jsonConfig,

  /// 支持 answererWrapper，但要自己在站内拿地址与令牌，手填到编辑页。
  manualConfig,

  /// 没有接口，只能复制题干到网页上人工搜。
  webSearch,
}

/// 站点公开文档里给出的查询契约：一键新建时直接预填到编辑页。
class BankTemplate {
  const BankTemplate({
    required this.apiUrl,
    this.method = 'POST',
    this.bodyTemplate = kDefaultBankBody,
    this.authHeader = 'Authorization',
    this.dataPath = 'data',
    this.questionField = 'question',
    this.answerField = 'answer',
    this.explanationField = 'explanation',
    this.contentType = 'json',
    this.extraHeaders = const <String, String>{},
    this.hint = '',
  });

  final String apiUrl;
  final String method;

  /// 令牌放在请求体里的题库用 `${token}` 占位（编辑页的「令牌」框照常填）。
  final String bodyTemplate;
  final String authHeader;
  final String dataPath;
  final String questionField;
  final String answerField;
  final String explanationField;

  /// `json` 或 `form`：表单型题库（ICodeF）发的是 `question=...`。
  final String contentType;

  /// 题库强制要求的额外请求头（万能的 `plat`、题库海的 `v`）。
  final Map<String, String> extraHeaders;

  /// 令牌格式提醒，例如「Bearer 前缀由你写进令牌框」。
  final String hint;
}

/// 按站点模板造一份待保存的配置；令牌留空，由用户在编辑页填。
AnswerBankProfile profileFromTemplate(BankSite site, String id) {
  final BankTemplate t = site.template!;
  return AnswerBankProfile(
    id: id,
    name: site.name,
    url: t.apiUrl,
    method: t.method,
    bodyTemplate: t.bodyTemplate,
    authHeader: t.authHeader,
    dataPath: t.dataPath,
    questionField: t.questionField,
    answerField: t.answerField,
    explanationField: t.explanationField,
    contentType: t.contentType,
    extraHeaders: t.extraHeaders,
  );
}