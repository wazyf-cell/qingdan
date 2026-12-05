/// 题库（脚本源）：ocsjs `answererWrapper` 契约的可用子集。
///
/// 为什么不复刻 ocsjs 的 `handler` / `data.xxx.handler` 脚本：那是要 eval 的
/// 任意 JS，本应用既不带 JS 引擎，也不该为用户粘贴的脚本开口子。标准契约
/// （`POST /search` → `{code:0,data:[{question,answer,explanation}]}`）开箱可用；
/// 字段名与数据路径都可改，非标准题库改字段即可，不必改代码。
///
/// 拆成三件是为了守住「单份源码 ≤300 行」：
/// - [answer_bank_model] 配置模型与请求渲染
/// - [answer_bank_parse] 响应解析与错误文案
/// - [answer_bank_match] 题干匹配与答案归一
/// - [answer_bank_validate] 按题型硬校验（M7.5）
///
/// 对外仍然只认 `answer_bank.dart` 这个入口（下面几行导出），调用方不用改 import。
library;

export 'answer_bank_match.dart';
export 'answer_bank_model.dart';
export 'answer_bank_parse.dart';
export 'answer_bank_validate.dart';