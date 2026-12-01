# FitnessApp（Gym Boy iOS）

将桌面端 [gym-boy](https://github.com/TomatoQt/gym-boy) 的本地健身记录能力迁移到 iOS：训练记录、计划、历史、身体数据、图表、导入导出与 `gym-boy-backup` 互通。

## 环境

- Xcode 15+（完整版，含 iOS Simulator）
- iOS 17+
- 可选：Apple ID（真机调试时在 Xcode → Settings → Accounts 登录）

## 打开与运行

```bash
cd ~/Projects/fitness-iOS
open FitnessApp.xcodeproj
```

在 Xcode 中选择 **FitnessApp** scheme 与任意 iPhone 模拟器，按 ▶ 运行。

若改了 `project.yml`，可重新生成工程：

```bash
xcodegen generate
```

## 核心库单测

```bash
swift test
```

## 数据与备份

- 数据库：`Application Support/FitnessApp/gym_boy.db`
- 日自动备份：`Application Support/FitnessApp/backups/`（保留 10 份）
- 完整备份格式：`format=gym-boy-backup` / `version=1`，可与桌面端「文件 → 完整备份」互导

## 模块

| 路径 | 说明 |
|------|------|
| `Sources/GymBoyCore` | 领域规则、SQLite、备份、导出、Demo |
| `FitnessApp` | SwiftUI 界面 |
| `Tests/GymBoyCoreTests` | 与桌面端对齐的金标准测试 |
