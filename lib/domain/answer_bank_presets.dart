/// 常见题库网站清单：设置页给「跳转 + 怎么接进来」的一条捷径。
///
/// 只做两件事：把用户送到站点，并说清这一站能不能直接导进本应用。
/// 不预置任何接口地址——各家的查询路径与令牌格式随时会变，写死一个
/// 过期地址只会让人以为「题库坏了」，不如让用户在站点上复制官方配置。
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
    required this.bodyTemplate,
    this.method = 'POST',
    this.authHeader = 'Authorization',
    this.dataPath = 'data',
    this.questionField = 'question',
    this.answerField = 'answer',
    this.explanationField = 'explanation',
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
  );
}

/// 站点可达性最后核对：2026-11-30（除考试资料网走根域跳转，其余直连均为 200；
/// 清单按「能直接接入」排在前面，纯网页查题的排在最后）。
const List<BankSite> kBankSites = <BankSite>[
  BankSite(
    name: '题库宝（言溪题库）',
    url: 'https://tk.enncy.cn',
    note:
        '注册后进「连接 OCS」页复制题库配置，回到本页用「导入 JSON」粘贴即可；'
        '也有免费额度。',
    kind: BankSiteKind.jsonConfig,
    template: BankTemplate(
      apiUrl: 'https://tk.enncy.cn/query',
      bodyTemplate:
          r'{"question": "${title}", "options": "${options}", '
          r'"type": "${type}", "token": "${token}"}',
      authHeader: '',
      hint: r'言溪的令牌放在请求体里：模板已带 ${token}，把个人中心的令牌粘进「令牌」框即可。',
    ),
  ),
  BankSite(
    name: '言溪在线搜题',
    url: 'https://tk.enncy.cn/online-search',
    note: '同一家的在线搜题页：暂时不接接口时，复制题干人工查。',
  ),
  BankSite(
    name: 'Wan 的 OCSAI 题库',
    url: 'https://ocs.wanfory.top',
    note: '注册后在「控制台」复制题库配置，用「导入 JSON」粘贴；DeepSeek + 联网搜题的托管题库。'
        '配置里地址自带个人令牌（…/api/answer/一串十六进制），整段粘贴即可。',
    kind: BankSiteKind.jsonConfig,
    // 契约来自控制台给出的 answererWrapper（2026-11-30 用户实测配置）：
    // POST /api/answer/<令牌>，请求体 title/type/options；响应 {code, question, answer, msg}，
    // 答案在最外层（code=1 时），所以数据路径是 `.`。
    template: BankTemplate(
      apiUrl: 'https://ocs.wanfory.top/api/answer/<把控制台地址里的令牌换成这里>',
      bodyTemplate:
          r'{"title": "${title}", "type": "${type}", "options": "${options}"}',
      authHeader: '',
      dataPath: '.',
      answerField: 'answer',
      explanationField: '',
      hint: 'Wan 的令牌就在地址里（/api/answer/ 后面那串），不用另填；'
          '响应按最外层解析（question / answer），失败原因在 msg。',
    ),
  ),
  BankSite(
    name: 'ZError 在线题库',
    url: 'https://tiku.zerrorai.com',
    note:
        '站内「我的 → 题库配置」给出接入配置，复制后「导入 JSON」；'
        '也可用模板手填令牌，另有校园题库需认证。',
    kind: BankSiteKind.jsonConfig,
    // 契约来自其公开文档 docs.zerror.cc/online/API-Documentation（2026-11-30 核对）：
    // POST api.zaizhexue.top/api/query，Authorization: Bearer token，
    // 响应 {success, data:{code, data: 答案, msg}} —— 答案在 data.data。
    template: BankTemplate(
      apiUrl: 'https://api.zaizhexue.top/api/query',
      bodyTemplate:
          r'{"title": "${title}", "options": "${options}", '
          r'"type": "${type}"}',
      answerField: 'data',
      explanationField: 'msg',
      hint: 'ZError 的令牌要带 Bearer 前缀，例如「Bearer abc123」，粘进「令牌」框即可；'
          '模板不带 images 字段，图片题不支持。',
    ),
  ),
  BankSite(
    name: 'OCS 题库（ICodeF）',
    url: 'https://icodef.com',
    note: 'OCS 网课助手官方题库，登录后在题库页拿令牌，按 answererWrapper 契约填地址与令牌。',
    kind: BankSiteKind.manualConfig,
  ),
  BankSite(
    name: '题库网',
    url: 'https://www.tiku.cn',
    note: '网页查题：复制题干到站内搜索，人工核对答案。不提供接口。',
  ),
  BankSite(
    name: '考试资料网',
    url: 'https://www.ppkao.com',
    note: '网页查题：覆盖职业考试与课程习题，人工核对。不提供接口。'
        '（2026-11-30 实测站点「整改中」，可能暂时打不开。）',
  ),
  BankSite(
    name: '考试宝',
    url: 'https://www.kaoshibao.com',
    note: '网页查题：题库量大，支持按题干搜；人工核对。不提供接口。',
  ),
  BankSite(
    name: '上学吧',
    url: 'https://www.shangxueba.com',
    note: '网页查题：课程习题与职业考题收录多，答案常带解析；人工核对。不提供接口。',
  ),
  BankSite(
    name: '刷刷题',
    url: 'https://www.shuashuati.com',
    note: '网页查题：搜题入口直接贴题干即可，大学课程题命中率不错；人工核对。不提供接口。',
  ),
];
