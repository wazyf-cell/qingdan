/// 只能网页查题的题库站：复制题干过去人工核对，没有公开接口。
///
/// 放在清单最后，与「能直接接进来」的那批分开——免得用户以为填个地址就能用。
library;

import 'answer_bank_templates.dart';

const List<BankSite> kWebSites = <BankSite>[
  BankSite(
    name: '言溪在线搜题',
    url: 'https://tk.enncy.cn/online-search',
    note: '同一家的在线搜题页：暂时不接接口时，复制题干人工查。',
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