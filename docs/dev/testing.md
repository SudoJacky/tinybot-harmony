# 测试与冒烟验证

仓库的验证分三层：Hypium 本地单元测试、基于编译产物的原生适配测试（`scripts/*.cjs`），以及必须在真机或模拟器上完成的手动检查。`scripts/test.ps1` 把前两层串成一次可重复的入口。

## 一次跑完

```powershell
devecocli build
devecocli check arkts
devecocli check lint entry
.\scripts\test.ps1
```

`devecocli check lint entry` 按项目配置检查当前唯一的应用模块，避免遍历仓库根目录的构建缓存。DevEco CLI 1.3.12 即使检出问题也可能返回退出码 0，请核对输出中的 `Issues` 或 JSON 报告的 `summary.issues`。

`test.ps1` 默认运行 `source` 与 `debug` 两组 Node 验证脚本（词条与内置 Skill 检查、账号、日志、浏览器、渲染、设置、预览、工具、编排、团队、文件备份恢复、引导、法务文档），再用 DevEco 的 `hvigorw test` 跑 Hypium 单元测试，并检查报告确实刷新且 `Failure: 0, Error: 0`、通过数非零。

很多脚本读取的是编译产物——**先构建，再运行**。文中标注“需构建”的项在没有产物时会失败，这不是代码回归。

## 生成资源与测试缓存

`.github/workflows/generated.yml` 在相关拉取请求和主分支推送时检查语言目录、内置 Skill 和离线脚本，并并行验证 `scripts/charts`、`scripts/math`、`scripts/office` 三组产物。每组在自己的目录运行 `npm ci --ignore-scripts` 和 `npm run check`。这些检查无需 DevEco、签名文件或根目录的 npm 依赖。

生成器共用 `scripts/generated.cjs`。加 `--check` 只比较内容，正常生成时只写入变化的文件。文本统一比较换行符，gzip 文件比较解压后的内容。

`scripts/arkts-test.cjs` 统一使用 DevEco 自带的 TypeScript。一次测试运行中，子进程按源码和装饰器选项复用转译结果。`createEtsLoader()` 从 `entry/src/main/ets/` 加载模块，系统依赖由测试显式提供。每个脚本仍在独立进程中执行，模块、模拟服务和会话数据彼此隔离。运行结束时清理本轮临时目录。单独执行某个脚本也能得到独立的验证结果。

## 两个系统版本

同一个 HAP 同时面向 HarmonyOS 6（API 20）与 HarmonyOS 7（API 26）。行为脚本用 `deviceInfo.sdkApiVersion` 模拟两条分支：26 走原有 http 与材质实现，20 走 rcp 传输与普通界面，因此不需要两台设备也能覆盖分支逻辑；真机/模拟器仍要跑一遍交互：

1. 列出设备，确认串口与系统版本：`devecocli device list`（API 20 模拟器名为 `Mate 90 Pro_OS6`）。
2. `devecocli run --device <serial>`：模拟器 Debug 包应自动进入引导或主页。真机按系统隐私授权流程进入。两种环境都需检查启动时的 JS 崩溃日志。
3. 依次打开：主页菜单与公告 Sheet、设置各页、外观（“光感效果”应显示“此系统不支持”）、画板（模拟器无手写能力时显示真实不支持状态）。
4. 冷启动、返回、前后台切换各一次，再查崩溃日志：`devecocli log --crash --bundle-name com.sudojacky.tinybot`。

### 重定向验证夹具

`scripts/redirect-fixture-server.cjs` 提供 301/302/303/307/308、相对 `Location`、循环、多跳、慢响应、404 与凭据回显，并把每次命中写成一行 JSON：

```powershell
node scripts\redirect-fixture-server.cjs 18770
hdc rport tcp:18770 tcp:18770
# 设备侧验证后查看命中记录：是否只有首跳、是否带上 Authorization
```

判定标准：定向拒绝的重定向请求只出现首跳，第二跳地址不得出现；`redirect: 'return'` 的网页读取应看到逐跳请求，且第 6 次跳转被拒绝。


## 脚本矩阵

| 脚本 | 覆盖内容 | 需构建 |
| --- | --- | --- |
| `build-locales.cjs --check` | 词条键一致性、占位符、代码中的 `t()` 引用 | 否 |
| `build-builtin-skills.cjs --check` | 内置 Skill 打包是否为最新 | 否 |
| `test-conversation-export.cjs` | 所选消息顺序与隔离、Markdown/HTML 标识、PNG 元数据 CRC 与像素载荷、长会话完整拼接、失败清理 | 否 |
| `test-conversation-share.cjs` | 消息勾选、预览后保存/分享、Markdown 选择范围、重复点击、失败与离开页面的临时文件清理 | 是（Debug 构建） |
| `test-workspace-backup-ui.cjs` | 编译后文件页的失败保存、内容无法预览时导出原始备份、重试与新文件状态 | 是 |
| `test-huawei-account.cjs` | 登录/取消、错误码脱敏、重启恢复、账号切换、退出与迟到回调、存储失败、未登录请求拦截 | 否 |
| `test-app-information.cjs` | 实际评分入口打开当前应用写评论页、重复点击、跳转或包信息读取失败提示与重试 | 否 |
| `test-feedback.cjs` | 匿名身份、UTF-16 限制、组合分页、已读、限流与恢复；附件上传、部分成功、超时核对、鉴权下载删除；最近 15 分钟日志缓冲、条数/字节边界、直接打包附加、选中状态同步与取消勾选，无日志检查弹窗；加 `--ui` 验证编译后的页面回调 | `--ui` 需 Debug 构建 |
| `test-developer-diagnostics.cjs` | 诊断采集、导出与生命周期 | 否 |
| `test-unified-logging.cjs` | 日志级别、脱敏、导出与禁用路径 | 否 |
| `test-browser.cjs` | 浏览器权限、接管与运行暂停 | 否 |
| `test-bing-search.cjs` | 内置搜索配置、ArkWeb 返回值解码、浏览器权限与控制权、取消和验证接管 | 否 |
| `test-bing-search-dom.cjs` | 真实 DOM 中桌面版与移动版标题链接、来源去重、重定向解码、异常链接和验证码识别；需可解析的 Playwright 依赖与本机 Edge | 否 |
| `test-browser-annotation.cjs` | 批注几何、导出与图片投递 | 否 |
| `test-code-highlight.cjs` | Markdown 代码高亮 | 否 |
| `test-markdown-performance.cjs` | 增量解析与全文一致性（含逐字符到达的图片行）、稳定块复用、离屏高度占位、流式正文即时更新 | 是 |
| `test-speech-orb.cjs` | 语音输入 UI 生命周期 | 是 |
| `test-startup-backup.cjs` | 新安装识别、升级排除、一次性提示记录、检测期间配置变化、云端失败重试；`--ui` 验证编译后的弹窗和恢复回调、隐私撤销与迟到结果 | `--ui` 需 Debug 构建 |
| `test-file-attachments.cjs` | 原件导入、读取、备份与草稿保存；拖入数据格式、去重、容量校验、会话切换、部分失败清理、保存重试和迟到回调；加 `--ui` 验证编译后的聊天接收回调 | `--ui` 需 Debug 构建 |
| `test-voice-composer.cjs` | 语音输入区交互 | 是 |
| `test-drawing-board.cjs` | 画板初始化/导出/像素释放/附件保存 | 是 |
| `test-skill-completion.cjs` | Skill 补全与输入框回调 | 是 |
| `test-appearance.cjs` | 外观偏好、保存回滚、启动应用顺序；API 20 不读取任何 `uiMaterial` 值，普通控件底色支持明暗主题；API 26 关闭光感时向组件传入 `Material.empty` | — |
| `test-api20-compat.cjs` | 运行时能力判断、定向拒绝/返回 3xx 的传输（http 与 rcp 两条路径）、SSE/MCP 实时回调与取消、接收过程中限制响应大小、空 PixelMap 创建、PDF 文字回退与模块缺失提示、网页逐跳校验、搜索拒绝重定向 | — |
| `test-storage-usage.cjs` | 双私有根目录、空名称附件引用、含修改备份与空备份目录的残留工作区、临时文件去重、部分删除的实际释放量、清理结果携带读取失败 | 否 |
| `test-settings-performance.cjs` | 设置响应与持久化 | 是 |
| `test-settings-navigation.cjs` | 设置子页草稿、保存失败、凭据保留与返回 | 是 |
| `test-page-transitions.cjs` | 页面首帧、进入/退出、快速反向操作、退出后释放、保留隐藏编辑器与浏览器、同步动画完成与浏览器关闭时序 | 是 |
| `test-tablet-workbench.cjs` | 平板与 2in1 的统一断点、图标栏与浮动会话详情、拖动分栏与自动收起/取消、侧栏标签与旁聊入口、侧栏展开/收起与对话宽度的同步过渡、输入区模型菜单与添加菜单、上下文与工具范围弹层的遮罩关闭和底部安全区、聊天状态保留、文件编辑退出确认与工作区隔离、最终回答预览的侧区路由与单实例切换 | 是 |
| `test-history-drawer.cjs` | 侧栏关闭动画、拖动与中断恢复 | 是 |
| `test-harness-features.cjs` | 搜索、交付、引用、生成图片的等待/对比/去重与运行时可靠性 | 否 |
| `test-preview-publication.cjs` | 预览发布集成 | 否 |
| `test-preview-references.cjs` | 真实发布与最终引用修复、流式/停止门禁、历史兼容、快照恢复、原位静态导出和无外框样式 | 是 |
| `test-preview-lifecycle.cjs` | 预览资源与惰性生命周期 | 是 |
| `test-turn-workflow.cjs` | 流式时间线投影、首个思考片段切换“正在思考”、思考单行实时更新与保留的过程行 | 是 |
| `test-resources.cjs` | 资源管理集成 | 否 |
| `test-tool-schemas.cjs` | 用 SDK 的 JSON Schema 校验器检查工具参数、编辑必填字段与三种协议请求结构 | 否 |
| `test-tool-catalog.cjs` | 完整工具及说明、稳定声明、旧发现回执兼容、权限撤销与编排保护 | 否 |
| `test-context-usage.cjs` | 上下文预算与用量 | 否 |
| `test-memory.cjs` | 记忆候选、来源与保存失败回滚 | 否 |
| `test-code-sandbox.cjs` | 沙箱执行、限额与恢复 | 否 |
| `test-orchestration.cjs` | 编排子调用、串行边界与回执；计算/写文件/预览/CSV/交付闭环，旧图表入口拒绝、历史图表恢复与导出，截图回传、失败修复、部分成功、取消与权限 | 否 |
| `test-tool-details.cjs` | 分类回执、失败状态与无损分页 | 否 |
| `test-window-viewport.cjs` | 窗口与视口尺寸 | 是 |
| `test-answer-speech-native.cjs` | 回答朗读分段、取消、后台释放 | 是 |
| `test-launch-actions-renderer.cjs` | 桌面快捷入口与服务卡片的编译后路由、草稿保留、忙碌和隐私门禁、语音一次性消费，以及两种尺寸的 FormLink | 是 |
| `test-team-board.cjs` | 共享任务按需创建、旧记录回显、删除与保存失败 | 否 |
| `test-custom-tools.cjs` | 完整版/自定义选择、14 项能力覆盖、旧配置迁移、目录与执行限制 | 否 |
| `test-custom-tools-renderer.cjs` | 能力行回调、联动开关、忙碌/归档时禁用 | 是 |
| `test-help-demo.cjs` | 帮助演示动画生命周期 | 是 |
| `test-hosted-privacy.cjs` | 系统签署版本、拒绝/重签、状态无法确认时的启动放行与后续复查、撤回授权、事件重新查询和 EntryAbility 同意前业务隔离 | 否 |
| `test-legal-documents.cjs` | 本地用户协议的实际编译读取路径、完整正文、错误展示与不再携带隐私正文 | 是 |
| `test-onboarding.cjs` | 首次使用和旧版升级判断、四步进度与失败回滚、账号门禁、偏好选择、模型保存及重试、暂离和完成 | 是 |

## 需要单独运行的验证

Hypium `ProjectFolders` 覆盖共享文件夹名称、数量、URI 去重、加载校验与模型上下文路径。`test-productivity-native.cjs` 还覆盖共享目录列表、嵌套创建、路径穿越与符号链接拒绝、不依赖重命名的直接写入、备份失败时禁止写入、部分写入后的备份保留与恢复，以及跨项目别名的版本竞争；系统选择器、持久化授权与设备重启后的激活需在 API 26 真机验证。

测试分组由 `scripts/run-tests.cjs` 统一登记，新增 `test-*.cjs` 未登记或登记的文件缺失时，入口会直接失败。Node 脚本默认最多并行跑 3 个，浏览器组默认串行。使用 `-Jobs 1` 可逐项查看实时输出。

```powershell
.\scripts\test.ps1 -Suite source             # 直接读取源码的主机测试，无需先构建
.\scripts\test.ps1 -Suite debug              # 源码 + Debug 产物测试，再运行 Hypium（默认）
.\scripts\test.ps1 -Suite release            # 源码 + Release 产物测试，再运行 Hypium
.\scripts\test.ps1 -Suite browser            # 显式运行 Playwright 浏览器测试，需已安装依赖
.\scripts\test.ps1 -Suite debug -List        # 只列出测试并校验登记完整性
.\scripts\test.ps1 -Suite debug -SkipHypium # 只运行 Node 测试
.\scripts\test.ps1 -Jobs 1                  # 串行运行 Node 测试
```

Debug 和 Release 组要求已有相应构建产物；浏览器组不属于默认入口。完整清单以 `-List` 输出为准。以下为专项覆盖索引，也可直接运行单个脚本：

| 脚本 | 场景 |
| --- | --- |
| `test-productivity-native.cjs` | 原生文件迁移、云备份、MCP 传输与确认流程、图片附件与图片协议编码、生成图片的可见标记/元数据与失败回滚、思考流与拒答丢弃；也可用 `DEVECO_STUDIO_HOME` 指定 SDK |
| `test-release-models.cjs` | Release 混淆产物的 Ability 初始化、画板全局上下文、画板动态加载/显示/再次打开与模型兼容性 |
| `test-send-motion.cjs` | 发送动效的编译后生命周期与坐标换算 |
| `test-thinking-motion.cjs` | 思考状态循环、交叉渐变与离屏暂停 |
| `test-project-tree.cjs` | 侧栏项目分组、普通聊天、空项目、同名项目、置顶与归档 |
| `test-thread-list-renderer.cjs` | 会话改名/删除/归档/置顶的排序与菜单、项目分组刷新；API 20 圆形按钮使用底色与轮廓，重绘时立即应用填充，避免绿色背景闪烁；保留显式主色填充及 API 26 材质动画 |
| `test-message-actions-renderer.cjs` | 改写、重新生成、分支按钮的忙碌/保存失败禁用，以及仅回答展示的 AI 标记 |
| `test-tool-details-renderer.cjs` | 工具详情与编排子调用更新回调 |
| `test-chat-disclosures.cjs` | 流式更新、过程重开、历史加载时的展开状态 |
| `test-launch-actions-renderer.cjs` | 快捷入口保存草稿、创建独立会话、忙碌拒绝 |
| `test-interactive-ui.cjs` / `test-interactive-ui-renderer.cjs` | 交互预览渲染与生命周期 |
| `test-usage-performance.cjs` | 10 万条请求的统计、分页、取消与事件循环响应 |
| `test-i18n-native.cjs` | 语言偏好与持久化 |

### 其他已登记脚本

下表补齐其余已登记脚本；构建要求与运行参数以 `test.ps1 -List` 输出为准。

| 脚本 | 场景 |
| --- | --- |
| `test-announcements.cjs` | 公告解析、原生传输与启动弹窗 |
| `test-background-generation.cjs` | 后台长时任务所有权、取消与真实请求范围 |
| `test-browser-dom.cjs` | 在真实浏览器中执行发布版浏览器脚本（Playwright） |
| `test-builtin-widgets-browser.cjs` | Edge 中的内置卡片与引导，含存储冲突、计时恢复、余额刷新动效及离线渲染。直接运行时可传入截图目录 |
| `test-browser-panel.cjs` | 编译后的地址回调与系统返回 |
| `test-composer-dismissal.cjs` | 输入框引用按钮在原生关闭过程中的回调与重复触发 |
| `test-config-compatibility.cjs` | 新版本快照回放、未知字段保留与降级提示 |
| `test-context-alignment.cjs` | 真实请求/上下文代码与脚本化模型的对齐 |
| `test-focus-lifecycle.cjs` | 焦点、菜单生命周期与原生渲染/定时器/导航时钟 |
| `test-gemini.cjs` | Gemini 原生协议编码、流解析与工具调用 |
| `test-liquid-toggle.cjs` | 液态开关的弹簧与手势状态 |
| `test-message-images-renderer.cjs` | 消息图片属性与原生模态所有权 |
| `test-model-dependencies.cjs` | 类型擦除后的值依赖检查 |
| `test-parallel-sessions.cjs` | 并行会话、运行时、视图模型与有序存储；旁聊的共享读取、独立运行、列表隐藏与按需带回 |
| `test-plan-progress.cjs` | 计划投影与编译后的 ArkUI 回调 |
| `test-prefix-cache.cjs` | 请求前缀、持久化投影与协议编码 |
| `test-preview-browser.cjs` | 预览浏览器的真实工具、会话与回执集成 |
| `test-preview-screenshot.cjs` | 发布、截图持久化与下一次模型请求 |
| `test-preview-surface.cjs` | 编译后预览表面的节点身份与生命周期 |
| `test-request-context.cjs` | 请求边界、预算与协议投射 |
| `test-review-invitation.cjs` | 完成信号、本机邀请历史与邀请控制器 |
| `test-search-settings-ui.cjs` | 搜索设置列表与详情页的编译后回调 |
| `test-search-settings.cjs` | 搜索设置持久化、提供方切换与密钥保留 |
| `test-speech-native.cjs` | 语音适配器的权限、引擎与生命周期回调 |
| `test-system-bars-native.cjs` | 系统栏回调与主题切换 |
| `test-tool-outcomes.cjs` | 工具结果回执、续跑与模型继续 |
| `test-tool-responsiveness.cjs` | 工具事件、投影与持久化路径的响应 |
| `test-usage-filter-sheet.cjs` | 用量筛选弹层的编译后方法 |
| `test-web-ui-browser.cjs` | ArkWeb 隔离宿主的浏览器集成（Playwright） |
| `test-office-preview-browser.cjs` | Office 预览与批注、PPT 新建和保存重开、数据粘贴、图表和表格、全稿审阅与版本核对、聊天跳转、按页截图、渐变和阴影、缩放和平移、2in1 缩略图排序与元素拖动、四边缩放、复制删除、图层和右键菜单 |
| `test-office-jobs.cjs` | 工作区 Office 文件读写、版本检查与交付、PPT 原始页锚点、表格样式和合并单元格保护、图表副本及内嵌工作簿、删除对象后的引用完整性 |
| `test-device-group-renderer.cjs` | 设备组页面与邀请入口、在线设备选择和全离线时的标题栏显示规则 |
| `test-web-ui-preflight.cjs` | UI 预检、修复轮次与探针生命周期 |

## 单元测试覆盖什么

`entry/src/test/` 下的 Hypium 测试不依赖真机和模型密钥，覆盖：流式分帧与工具参数组装、多轮执行、取消、步数上限、执行前落盘失败、工具错误恢复、历史协议还原、工作区路径边界、Provider 注册、配置快照、事件顺序、运行收尾、指令顺序、压缩与历史回放、会话隔离。

新增工具或 Provider 时，连同对应单测一起提交；测试文件与被测代码同模块，命名 `*.test.ets`。

## 手动检查

编译产物测试替代不了设备验证。至少检查：

1. 冷启动进入会话、发送与停止、长回答滚动。
2. 工具审批弹层、拒绝后模型如何继续。
3. 文件修改后的差异审阅与恢复。
4. 交互预览卡片的渲染、截图与重新打开会话后的恢复。
5. 明暗主题切换、字号切换、英文界面换行。
6. 覆盖升级后会话、草稿、工作区与凭据仍在。
7. 在大屏（平板或 2in1）上检查命令面板、会话详情、旁聊与拖动自动收起；2in1 另检查 360 × 420 vp 最小窗口、720 / 796 vp 断点、右键菜单与分栏记忆。

重复恢复回归可使用包含大文件的测试备份。首次恢复后核对文件数和 SHA-256，再导入同一份备份。确认页应跳过已有会话，确认后文件的内容和修改时间应保持一致。修改测试会话的消息或工具设置后再次导入，应提示另存冲突副本。

## 历史验证记录

2026-12-17，1.4.0（`1004000`）通过 120 项 Debug 回归脚本和 293 项 Hypium 测试。`entry/src` 下 613 个 ArkTS 文件分批检查无错误。正式签名包另行验证。

2026-12-13，1.3.10（`1003010`）通过 114 项 Debug 回归脚本和 293 项 Hypium 测试。在 Mate 70 Pro+ 上用同版本签名 Debug 主包覆盖安装后，已打开历史会话、查看项目文件列表，并确认未发送草稿仍在。正式签名包跨版本升级另行验证。

2026-12-08，`release/1.3.9`（`1003009`）的干净 Debug 构建、111 项 Debug 回归脚本和 318 项 Hypium 测试通过。Mate 90 Pro 模拟器（HarmonyOS 7、API 26）通过 1.3.8 → 1.3.9 覆盖升级和本地备份重复恢复。大数据样本、实测范围和发布前待测项见 `docs/distribution/CLOUD-TEST.txt`。

2026-10-02 阶段：154 项 Hypium、16 项原生适配测试通过，81 个 ArkTS 源文件检查无错误；Mate 70 Pro+ 真机验证表单提交续跑、计划更新、原生图表、文件创建/唯一替换/搜索/按行读取、差异预览与恢复。OAuth、图片接口和模型发现使用模拟服务验证协议、取消/确认及凭据边界，尚未完成实际 OAuth 服务与图片模型的端到端联调。

同日记忆修正后：Hypium 增至 158 项全部通过，83 个 ArkTS 文件检查无错误，新增覆盖候选不落盘、空/无效结果不回退原文、取消、来源与范围、去重及保存失败回滚。

2026-10-02 自动测试：88 个 ArkTS 源文件检查无错误，186 项 Hypium 与 16 项原生适配测试通过，覆盖运行中追加、第二批招募、权限与会话隔离、持久化交接、等待与取消、产物变化检测、同轮整合及重启恢复。

以上数字属于当时版本，不代表当前构建通过；当前验证以 `scripts/test.ps1` 的实际输出为准。

## 平板适配冒烟

在 MatePad 模拟器或平板上验证：宽窗口会话常驻；打开文件后对话与文件并排；中等窗口打开侧区时收起常驻会话栏；窄窗口恢复会话抽屉和全屏文件。连续旋转或拖动分屏边界，检查草稿、消息滚动位置、未保存文件内容和生成中的回答仍保留。编辑文件时关闭侧区或重新打开工作区，应出现放弃修改确认；取消后继续编辑。切换到另一个项目后，文件标题仍指向原项目，引用操作应阻止跨工作区添加。

先在聊天预览中操作表单并往返全屏，检查表单值和页面状态保留。再用“在侧区打开”查看同一发布快照，检查聊天中不同时运行同一预览；侧区会另建页面，进入或离开时不要求保留临时表单值和 JavaScript 状态。关闭侧区后，聊天中的预览应能继续操作。窄屏回归会话抽屉、返回、附件与文件编辑保存流程。

## 大屏冒烟（平板与 2in1）

先在平板或 2in1 上验证共用的工作台行为：

1. 命令面板：Ctrl+K 与标题栏搜索按钮都能打开；输入 `>` 只显示命令，↑↓ 与 Enter 可用，Esc 关闭；侧栏占满内容区时 Ctrl+K 仍可用，其他聊天快捷键暂停。
2. 会话详情：更多菜单进入后能看到工作区文件、应用内浏览器、新建旁聊与最近产物；窗口至少 1240 vp 且没有标签时，详情以 320 vp 浮动卡片显示。
3. 旁聊：从侧栏、标签栏“+”或命令面板新建；发送后主会话不受影响；带回主会话后引用出现且按钮显示“已带回主会话”；删除旁聊需确认；删除主会话时旁聊一起删除。
4. 拖动两条分隔线：越界 32 vp 后松手收起会话栏或关闭侧栏，拖动中取消恢复原宽度；2in1 上双击或聚焦后按 Enter 恢复默认宽度。
5. 会话搜索结果带消息摘要，筛选菜单显示已归档条目数；图标栏只保留新建对话、搜索与设置。
6. 调用一次 `image_gen`：生成中显示参考图或等待动画；完成后看到“AI生成”标记，单张参考图时可滑动对比，点左侧打开参考图、点右侧打开结果；重新进入会话后图片仍可打开。

2in1 另需验证：

1. 窗口缩到 360 × 420 vp 仍能输入、打开会话与侧栏；窗口尺寸低于限制时布局按实际宽度降级。
2. 720 vp 起出现常驻会话栏，缩到 719 vp 回到单栏；796 vp 以下打开侧栏时对话隐藏，达到 796 vp 后并排；会话栏范围为 224–360 vp。
3. 拖动后重启应用，宽度与收起状态保留；窗口变窄再拉宽，分栏按保存值恢复。
4. 右键会话行、消息、记忆与工作区文件行，菜单与对应的按钮入口一致。
5. 最小化窗口后完成通知按后台规则到达，重新激活时草稿已保存；关闭窗口再打开，队列仍处于暂停状态。

平板另需验证：840 vp 起进入工作表，会话栏为 264–420 vp；重启后分栏回到默认宽度（平板不写 `pc.*` 布局键）。
