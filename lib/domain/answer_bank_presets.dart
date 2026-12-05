/// 常见题库网站清单：设置页给「跳转 + 怎么接进来」的一条捷径。
///
/// 只做两件事：把用户送到站点，并说清这一站能不能直接导进本应用。
/// 能直接接的那批带 [BankTemplate]，一键预填；其余只给站点与说明。
///
/// 拆成三件守 300 行：本文件只做模型导出与两份清单的合并，
/// 站点数据在 `answer_bank_sites_api.dart` / `answer_bank_sites_web.dart`。
library;

import 'answer_bank_sites_api.dart';
import 'answer_bank_sites_web.dart';
import 'answer_bank_templates.dart';

export 'answer_bank_sites_api.dart';
export 'answer_bank_sites_web.dart';
export 'answer_bank_templates.dart';

/// 站点可达性最后核对：2026-11-30（除考试资料网走根域跳转，其余直连均为 200）。
/// 排序：能一键预填的接口站在前，纯网页查题的在后。
const List<BankSite> kBankSites = <BankSite>[
  ...kApiSites,
  ...kWebSites,
];