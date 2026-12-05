/// 能直接接进应用的题库站点（有公开接口的那一批）。
///
/// 地址、方法、参数、答案路径逐条来自
/// `相关来源或素材/tikuAdapter-main.zip` 的 `internal/search/*.go`（2026-09-20 版），
/// 以及 `相关来源或素材/一些脚本/3.txt` 里 `answerApi` 的实际调用。
library;

import 'answer_bank_templates.dart';

const List<BankSite> kApiSites = <BankSite>[
  BankSite(
    name: '题库宝（言溪题库）',
    url: 'https://tk.enncy.cn',
    note: '注册后进「连接 OCS」页复制题库配置，回到本页用「导入 JSON」粘贴即可；'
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
    note: '站内「我的 → 题库配置」给出接入配置，复制后「导入 JSON」；'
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
    note: 'OCS 网课助手官方题库，免费档限流；令牌来自微信公众号「一之哥哥」发 token。'
        '接口是表单提交，不是 JSON。',
    kind: BankSiteKind.jsonConfig,
    // tikuAdapter internal/search/icodef.go：POST form question=，响应
    // {code:1, data:"A#B", msg}，答案是一个用 # 分隔的字符串。
    template: BankTemplate(
      apiUrl: 'https://cx.icodef.com/wyn-nb?v=4',
      contentType: 'form',
      bodyTemplate: r'question=${question}&type=${type}',
      dataPath: 'data',
      hint: '令牌放「令牌」框（请求头 Authorization，原样发，不要把 Bearer 写错）；'
          '没有令牌也能试，命中率低且容易触发流控。',
    ),
  ),
  BankSite(
    name: '万能题库',
    url: 'https://lyck6.cn',
    note: '免费档直接可用但限流；付费档按次计费，地址里带 10 位令牌。'
        '两者都是 JSON，答案在 result.answers。',
    kind: BankSiteKind.jsonConfig,
    template: BankTemplate(
      apiUrl: 'http://lyck6.cn/scriptService/api/autoFreeAnswer',
      bodyTemplate:
          r'{"question": "${question}", "options": "${options}", '
          r'"type": "${type}"}',
      authHeader: '',
      dataPath: 'result.answers',
      extraHeaders: <String, String>{'plat': '0'},
      hint: '买了付费档就把地址换成 '
          'http://lyck6.cn/scriptService/api/autoAnswer/<10位令牌>，其余不动。',
    ),
  ),
  BankSite(
    name: '爱点题库',
    url: 'https://www.51aidian.com',
    note: '免费接口会限流；付费接口按次购买、不限流。响应是 qlist 数组，答案是选项字母列表。',
    kind: BankSiteKind.jsonConfig,
    template: BankTemplate(
      apiUrl: 'http://new.api.51aidian.com/publics/newapi/freedirect',
      bodyTemplate: r'{"question": "${question}", "token": "${token}"}',
      authHeader: '',
      dataPath: 'qlist',
      answerField: 'answer',
      explanationField: '',
      hint: '付费档把地址换成 http://new.api.51aidian.com/publics/newapi/direct，'
          '令牌仍填在「令牌」框（走请求体）。',
    ),
  ),
  BankSite(
    name: '柠檬题库',
    url: 'https://www.lemtk.xyz',
    note: '需注册拿令牌，Authorization 里带 Bearer 前缀。答案在 data.answer，用 # 分隔。',
    kind: BankSiteKind.jsonConfig,
    template: BankTemplate(
      apiUrl: 'https://api.lemtk.xyz/api/v1/mcx',
      bodyTemplate:
          r'{"v": "1.0", "question": "${question}", "uid": "703382225"}',
      dataPath: 'data',
      hint: '令牌框里要自己写「Bearer 」前缀再粘令牌，例如「Bearer abc123」。'
          'uid 是公开接口里的固定值，保持默认。',
    ),
  ),
  BankSite(
    name: '题库海',
    url: 'https://shop.tikuhai.com',
    note: '付费题库，需令牌。请求头要带版本号 v，答案是 data.answer 数组。',
    kind: BankSiteKind.jsonConfig,
    template: BankTemplate(
      apiUrl: 'https://api.tikuhai.com/search',
      bodyTemplate:
          r'{"question": "${question}", "options": "${options}", '
          r'"type": "${type}", "key": "${token}", "questionData": ""}',
      authHeader: '',
      dataPath: 'data',
      answerField: 'answer',
      explanationField: '',
      extraHeaders: <String, String>{'v': '0.1.0'},
      hint: '令牌填在「令牌」框（走请求体 key 字段），不要放请求头。',
    ),
  ),
  BankSite(
    name: 'tikuAdapter（自建聚合）',
    url: 'https://github.com/itihey/tikuAdapter',
    note: '自己跑一个 tikuAdapter，一个地址就能同时查它的 8 个源（含免费档）。'
        '本应用不内置服务，只填你自己那台的地址。',
    kind: BankSiteKind.jsonConfig,
    // tikuAdapter 的标准响应：{answer:{answerKey, answerText, bestAnswer, allAnswer}}，
    // allAnswer 是「同一条答案的多种写法」的二维数组。
    template: BankTemplate(
      apiUrl: 'http://192.168.1.10:8060/adapter-service/search',
      bodyTemplate:
          r'{"question": "${question}", "options": "${options}", "type": "${type}"}',
      authHeader: '',
      dataPath: 'answer.allAnswer',
      answerField: 'answer',
      explanationField: '',
      hint: '先把地址里的 192.168.1.10:8060 换成你跑 tikuAdapter 那台的局域网地址；'
          '要限定用哪些源就在地址后加 ?use=icodef,wanneng。',
    ),
  ),
  BankSite(
    name: '自定义题库',
    url: 'https://github.com/itihey/tikuAdapter/tree/main/configs',
    note: '任何返回 JSON 的题库都能接：填地址、请求体模板、答案路径即可。'
        '字段对不上就改「响应字段」里那几项，不用改代码。',
    kind: BankSiteKind.jsonConfig,
    template: BankTemplate(
      apiUrl: 'https://your-bank.example/search',
      bodyTemplate:
          r'{"question": "${question}", "options": "${options}", "type": "${type}"}',
      hint: r'把地址与请求体换成对方文档给的写法；占位符支持 ${question} / ${options} / '
          r'${type} / ${title} / ${token}。',
    ),
  ),
];