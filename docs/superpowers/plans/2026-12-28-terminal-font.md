# 终端字体实现计划

> **面向 AI 代理的工作者：** 使用 executing-plans，逐阶段验证并交付。

**目标：** 自定义终端字体，每阶段由用户推送到 XiaoCRQ/Conduit 构建 ARM64 测试包。

**架构：** 保留原 Nerd 设置键，替换内置字体资源；自定义字体注册到 Flutter，设置预览与终端共享字体族。只新增测试工作流，不改发布流程。

**技术栈：** Flutter 3.47.8、file_picker、path_provider、FontLoader、GitHub Actions。

**规格：** 已确认的三项分段按钮设计：系统等宽、Nerd 字体（默认 CaskaydiaCove KaiTi NF）、自定义。直接替换而非新增内置二级选择；用户字体不进入备份。

## 全局约束

保留 fronts 原件；不修改连接协议；不自动提交或推送。每阶段推送 feature/custom-terminal-font 后下载独立包名的 ARM64 测试 APK（首版 Debug，第二阶段起 Release 优化），实机验证后继续。

## 审查重点（Review Focus）

- 旧 Nerd 偏好仍选新字体，系统等宽不变。
- 小部件与终端使用同一内置文件。
- 取消选择不改变状态。
- 损坏文件不能覆盖已导入的字体。
- 重启或恢复备份时缺失文件回退内置字体。

## 任务 1：内置字体与测试包
- [x] 验证 pubspec.yaml、lib/core/theme/terminal_appearance.dart、Android TerminalWidget.kt 指向同一新字体，先运行资源断言观察旧映射失败，再替换并复测。
- [x] 新建 .github/workflows/android-test.yml，android/app/build.gradle.kts 仅测试构建添加包名后缀。actionlint 及资源断言通过。
- [x] GitHub Actions 52258847785 成功，实机确认字体替换。Debug 包超过 60 MB 且掉帧；混排与桌面小部件另待验证。
- 决策：按约定使用免 Secrets 的临时调试签名，不缓存密钥。跨次构建可能需卸载测试版并丢失测试数据。

## 任务 2：本地导入
- [x] 在 test/core/custom_font_test.dart 覆盖选择与恢复；在 lib/core/theme/theme_controller.dart 与 theme_preferences_repository.dart 保存自定义选择及私有文件标识。
- [x] lib/core/presentation/theme_sheet.dart 接入选择、更换、移除及双语预览，lib/features/terminal/presentation/terminal_page.dart 与 widgets/terminal_surface.dart 使用新字体及内置回退。
- [x] 调整测试工作流为 Release 优化及独立测试签名；本地 Dart 隔离验证导入、并发保存、畸形表拒绝、切换及恢复。
- [ ] Actions 编译并实测大小、帧率、取消、重启和切换后保留文件。

## 任务 3：异常及兼容
- [ ] 补充非法、缺失、过大文件及备份恢复测试，再验证 lib/features/backup/data/app_backup_service.dart 回退逻辑；运行 flutter analyze 与 flutter test，实机检查损坏文件不改变选择、旧偏好兼容。
