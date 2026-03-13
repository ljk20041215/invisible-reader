# 隐形小说阅读器技术方案

## 1. 技术目标

围绕 PRD 的 MVP，优先解决以下问题：

- 右侧触发条的命中与唤出
- 透明、无边框、置顶阅读窗口
- 阅读窗口的拖动、缩放与隐藏
- 本地书籍导入、书架管理与阅读进度持久化
- `txt` / `epub` 基础解析

## 2. 技术栈建议

- 语言：`Swift`
- UI：`SwiftUI`
- 窗口与事件控制：`AppKit`
- 本地存储：首版可用 `JSON + Application Support`，后续再升级 `SQLite`
- 文本阅读渲染：`SwiftUI` 原生文本视图
- EPUB 解析：首版建议拆包 + 解析 OPF/NCX/HTML，正文渲染优先兼容基础内容，不追求完整样式还原

## 3. 总体架构

采用混合架构：

- `SwiftUI` 负责界面和状态绑定
- `AppKit` 负责菜单栏、透明窗口、置顶、热区窗口、鼠标事件与窗口级别控制

核心模块：

1. `MenuBar`
负责菜单栏入口、导入、打开书架、打开设置。

2. `HotZone`
负责屏幕右侧极细触发条窗口，命中后显示阅读窗口。

3. `ReaderWindow`
负责无边框、透明、置顶阅读窗口，以及显示/隐藏、位置尺寸保存。

4. `Library`
负责导入书籍、书架列表、最近阅读、删除书籍。

5. `ReaderEngine`
负责 `txt` / `epub` 文本内容装载、章节组织、滚动/分页模式切换、阅读进度维护。

6. `Settings`
负责字体、字号、行距、字色、可读性模式等用户配置。

## 4. 窗口设计

### 4.1 菜单栏

- 应用默认以菜单栏形态运行
- 通过菜单栏打开书架、设置、导入
- 不在 Dock 中强调存在感

### 4.2 热区窗口

- 位于屏幕右侧
- 宽度极窄，例如 `2-4pt`
- 默认透明或近透明
- 接收鼠标移动事件
- 鼠标悬停后通知 `ReaderWindowController` 显示阅读窗口

### 4.3 阅读窗口

- `NSPanel` 或无边框 `NSWindow`
- `level` 为浮层级别，保持置顶
- 背景透明
- 通过 SwiftUI 承载阅读内容
- 支持拖动、缩放、位置与尺寸持久化
- 鼠标退出后立即隐藏

## 5. 数据模型

### 5.1 Book

- `id`
- `title`
- `author`
- `format`
- `fileURL`
- `coverURL`
- `chapters`
- `lastOpenedAt`

### 5.2 ReadingProgress

- `bookID`
- `chapterIndex`
- `paragraphOffset`
- `pageIndex`
- `mode`
- `updatedAt`

### 5.3 ReaderSettings

- `fontName`
- `fontSize`
- `lineSpacing`
- `textColor`
- `readabilityMode`
- `windowFrame`

## 6. 本地存储

首版采用轻量方案：

- 元数据文件：`Application Support/InvisibleReader/library.json`
- 阅读设置：`Application Support/InvisibleReader/settings.json`
- 导入书籍副本：`Application Support/InvisibleReader/Books/`

这样实现成本低，足够支撑个人工具 MVP。若后续需要全文检索、复杂书架筛选，再迁移到 `SQLite`。

## 7. 文件导入策略

### 7.1 TXT

- 直接读取文本
- 自动尝试常见编码
- 按规则拆章节
- 若未识别章节，则按全文连续阅读

### 7.2 EPUB

- 解压 EPUB
- 解析 `container.xml`
- 读取 `content.opf`
- 获取 spine、manifest、导航目录
- 读取 HTML/XHTML 正文
- 首版只保留基础文本内容与章节结构

## 8. 阅读模式设计

### 8.1 滚动模式

- 使用纵向滚动容器
- 保存章节位置或全文偏移
- 适合连续阅读

### 8.2 分页模式

- 按窗口尺寸与字体排版动态分页
- 保存当前页索引
- 支持左右方向键与触控板翻页

## 9. 关键技术难点

### 9.1 鼠标移出立即隐藏

这是高风险交互。要重点处理：

- 鼠标是否从阅读区移到菜单层
- 滚动/点击期间是否误判离开
- 翻页手势是否触发隐藏

建议实现上对“窗口内容区”和“边框外若干像素容错区”做统一判断，避免极小位移就闪退。

### 9.2 透明背景的可读性

必须提供两种渲染策略：

- 纯透明 + 文字阴影/描边
- 淡色遮罩底 + 文字

并允许快速切换。

### 9.3 EPUB 兼容

EPUB 不是单一文本格式，首版不要追求 CSS 完整还原。只保留：

- 正文文本
- 标题层级
- 章节目录

## 10. 推荐开发顺序

1. 打通菜单栏 + 热区窗口 + 阅读窗口的显示/隐藏链路
2. 实现 `txt` 导入与正文显示
3. 实现阅读进度保存
4. 实现滚动模式与分页模式
5. 实现书架
6. 接入 `epub`
7. 打磨可读性与窗口交互细节
