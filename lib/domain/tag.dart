import 'timestamps.dart';

/// 标签（F11，P1）。
///
/// 表结构在 M1 迁移 v2 就位（避免 M2/M3 改写入路径），但 M1 不提供用例与 UI。
class Tag {
  const Tag({
    required this.id,
    required this.name,
    this.color,
    this.modifiedTime,
    this.lastSyncedJson,
  });

  final String id;
  final String name;

  /// 展示色（可空；格式由 UI 层约定，如 '#RRGGBB'）。
  final String? color;
  final DateTime? modifiedTime;
  final String? lastSyncedJson;

  Tag copyWith({
    String? name,
    String? color,
    DateTime? modifiedTime,
    String? lastSyncedJson,
  }) =>
      Tag(
        id: id,
        name: name ?? this.name,
        color: color ?? this.color,
        modifiedTime: modifiedTime ?? this.modifiedTime,
        lastSyncedJson: lastSyncedJson ?? this.lastSyncedJson,
      );

  factory Tag.fromMap(Map<String, Object?> map) => Tag(
        id: map['id']! as String,
        name: map['name']! as String,
        color: map['color'] as String?,
        modifiedTime: msToDateTime(map['modified_time'] as int?),
        lastSyncedJson: map['last_synced_json'] as String?,
      );

  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'name': name,
        'color': color,
        'modified_time': dateTimeToMs(modifiedTime),
        'last_synced_json': lastSyncedJson,
      };

  factory Tag.fromJson(Map<String, Object?> json) => Tag(
        id: json['id']! as String,
        name: json['name']! as String,
        color: json['color'] as String?,
        modifiedTime: msToDateTime(json['modifiedTime'] as int?),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'color': color,
        'modifiedTime': dateTimeToMs(modifiedTime),
      };
}

/// 任务 ↔ 标签关联（多对多）。
///
/// v7 起补了 `id`（`<taskId>:<tagId>`）与 `modifiedTime`：同步层按 `id` 读写、
/// 落基线、按 `modifiedTime` 做 LWW，复合主键那一套它用不上。`id` 是派生的，
/// 由 [TaskTag.of] 统一生成，不从外部传，避免两处拼出不同的串。
class TaskTag {
  const TaskTag({
    required this.taskId,
    required this.tagId,
    this.modifiedTime,
  });

  TaskTag.of({
    required this.taskId,
    required this.tagId,
    DateTime? modifiedTime,
  }) : modifiedTime = modifiedTime ?? DateTime.now().toUtc();

  final String taskId;
  final String tagId;

  /// 关联本身的最后修改时间（挂/摘）。null = 老数据，同步时按需补。
  final DateTime? modifiedTime;

  /// 同步主键：`<taskId>~<tagId>`。
  ///
  /// 分隔符用 `~` 而不是 `:`：这个 id 会直接成为云端文件名
  /// （`entities/task_tag/<id>.json`），而 Windows 文件名不允许冒号，
  /// 本地文件夹后端一写就抛。task/tag 的 id 是 base36 字母数字，不含 `~`。
  String get id => '$taskId~$tagId';

  factory TaskTag.fromMap(Map<String, Object?> map) => TaskTag(
        taskId: map['task_id']! as String,
        tagId: map['tag_id']! as String,
        modifiedTime: map['modified_time'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(map['modified_time']! as int,
                isUtc: true),
      );

  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'task_id': taskId,
        'tag_id': tagId,
        'modified_time': modifiedTime?.millisecondsSinceEpoch,
      };
}
