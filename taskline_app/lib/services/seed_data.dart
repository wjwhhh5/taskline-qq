import '../models/task_models.dart';

/// Clean anonymous demo tasks shown on first launch when no local state exists.
List<TodoTask> buildInitialSeedTasks() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  return [
    TodoTask(
      id: 'demo_homework_1',
      title: '提交《数字电子技术》第 5 次作业（学习通拍照上传）',
      summary: '课程群提醒明天 21:00 前完成第 5 次书面作业并拍照上传至学习通平台。',
      source: TaskSource.qq,
      chatName: '2026数字电子技术课程群',
      chatId: 'demo_group_1',
      sender: '学习委员',
      dueDate: today.add(const Duration(days: 1, hours: 21)),
      dueLabel: '明天 21:00',
      messageTime: now.subtract(const Duration(hours: 2)),
      category: TaskCategory.homework,
      priority: TaskPriority.urgent,
      extractedByAi: true,
      fingerprint: 'demo:homework_1',
      evidences: [
        RawMessageEvidence(
          source: TaskSource.qq,
          chatName: '2026数字电子技术课程群',
          chatId: 'demo_group_1',
          sender: '学习委员',
          timestamp: now.subtract(const Duration(hours: 2)),
          content: '@全体成员 明天晚上21:00前要交数电第5次作业，记得拍照上传学习通。',
        ),
      ],
    ),
    TodoTask(
      id: 'demo_lab_1',
      title: '《近代物理实验》预习报告 + 实验课',
      summary: '理科楼实验室 B520，提前从群文件下载讲义并完成预习报告（含实验名称、目的、仪器、原理）。',
      source: TaskSource.qq,
      chatName: '近代物理实验教学群',
      chatId: 'demo_group_2',
      sender: '实验指导老师',
      dueDate: today.add(const Duration(days: 3, hours: 14, minutes: 30)),
      dueLabel: '3天后 14:30',
      messageTime: now.subtract(const Duration(days: 1)),
      category: TaskCategory.lab,
      priority: TaskPriority.normal,
      extractedByAi: true,
      fingerprint: 'demo:lab_1',
      evidences: [
        RawMessageEvidence(
          source: TaskSource.qq,
          chatName: '近代物理实验教学群',
          chatId: 'demo_group_2',
          sender: '实验指导老师',
          timestamp: now.subtract(const Duration(days: 1)),
          content: '@全体成员 实验讲义已上传群文件，请同学们提前写好预习报告，实验地点理科楼B520。',
        ),
      ],
    ),
    TodoTask(
      id: 'demo_exam_1',
      title: '大学英语四六级笔试（提前打印准考证）',
      summary: '提前登录报名网站打印准考证，考试当天带齐准考证、身份证、学生证，严禁携带电子设备入场。',
      source: TaskSource.qq,
      chatName: '年级通知群',
      chatId: 'demo_group_3',
      sender: '辅导员',
      dueDate: today.add(const Duration(days: 8, hours: 9)),
      dueLabel: '8天后 09:00',
      messageTime: now.subtract(const Duration(days: 2)),
      category: TaskCategory.exam,
      priority: TaskPriority.urgent,
      fingerprint: 'demo:exam_1',
      evidences: [
        RawMessageEvidence(
          source: TaskSource.qq,
          chatName: '年级通知群',
          chatId: 'demo_group_3',
          sender: '辅导员',
          timestamp: now.subtract(const Duration(days: 2)),
          content: '@全体成员 四六级准考证已开放打印，考试必须携带准考证、身份证、学生证。',
        ),
      ],
    ),
    TodoTask(
      id: 'demo_guide_1',
      title: '开启权限并填入 API Key，开始自动提炼你的 QQ 待办',
      summary: '在设置中填入你自己的 DeepSeek / OpenAI 兼容 API Key；Android 端开启「通知使用权」后，手机 QQ 收到群通知即可自动排入时间线。',
      source: TaskSource.manual,
      chatName: '使用指南',
      chatId: 'guide',
      sender: '拾务 TaskLine',
      dueDate: null,
      dueLabel: '快速上手',
      messageTime: now,
      category: TaskCategory.notice,
      priority: TaskPriority.low,
      fingerprint: 'demo:guide_1',
    ),
  ];
}
