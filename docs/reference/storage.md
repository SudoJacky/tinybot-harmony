# 磁盘布局

Tinybot 用本地加密的 ArkData 关系型数据库 `tinybot.db` 保存会话、配置、用量、生活看板和卡片。设备偏好由 ArkData Preferences 保存，凭据由 Asset Store Kit 保存。附件、工作区原件和诊断导出保存在应用沙箱的文件目录。会话与项目如何共享目录见[项目与共享工作区](/guide/projects)，云备份的使用流程见[华为云空间备份](/guide/cloud-backup)。

## 更新后自动迁移

首次打开新版时，应用读取旧会话索引、用量账本和生活看板文件，写入数据库并逐条读回校验。导入和完成标记在同一事务内提交。失败时保留旧文件，启动会报告错误，下次打开可重试。完成后，会话、用量、看板和卡片的读写均使用数据库。旧版文件原样留在沙箱中，作为更新前的副本。

会话 ID、顺序、消息、工具回执和工作区引用随记录保留。超长会话分块存储。看板和卡片在工作区及 `.tinybot` 备份中仍使用原有逻辑路径。备份导出读取当前数据库内容，旧格式备份可导入数据库。本机主库继续提供应用读写。手动设备传输使用独立的加密分布式库 `TinybotDeviceTransfer.db`，华为云空间和 WebDAV 新建的快照仅包含配置。

如果系统无法解开本机数据库密钥，启动页会显示可读取的升级前副本和已发现的云备份。恢复使用新的加密数据库，原数据库与工作区文件继续保留。升级前副本以页面显示的时间为准。选择云备份时，从备份页导入到新数据库。恢复期间暂停自动云备份，避免恢复前的内容覆盖现有快照。

## 目录树

UIAbility 的 `filesDir` 保留旧版会话和用量，并存放诊断日志。应用级 `ApplicationContext.filesDir` 存放附件、工作区与 CPU Profile。

```text
<ability filesDir>/
├─ sessions-v2/                  旧版会话目录，升级后原样保留
│  ├─ index.json                 会话清单 + 全局配置
│  ├─ <uuid>.json                每个会话一个文件
│  └─ index.json.tmp             清单提交的中间文件
├─ usage-records/               旧版用量目录，升级后原样保留
│  ├─ index.json                 {"version":1,"pages":N}
│  └─ 0.json、1.json …           每页 256 条用量记录
├─ tinybot-v1.json               旧版单文件会话，迁移后保留
├─ usage-ledger.json             旧版单文件用量，迁移后保留
├─ performance-current.jsonl     诊断日志（当前）
└─ performance-previous.jsonl    诊断日志（上一份）

<app filesDir>/
├─ attachments/
│  └─ <id>.jpg                   图片附件，JPEG
├─ workspace/
│  └─ <workspaceId>/
│     ├─ …                       会话或项目文件
│     ├─ attachments/<附件ID>/<文件名>   文本与文档原件
│     ├─ generated-images/<uuid>.png    图片工具生成的结果
│     ├─ mini-apps/<appId>/
│     │  ├─ app.json             小程序清单、页面与版本历史
│     │  └─ data*.json           用户数据；v2 由清单的 dataFile 指定正式文件
│     └─ .tinybot-review/        修改前基线，界面审阅用
└─ tinybot-cpu.json              CPU Profile 导出

<cacheDir>/
├─ backup-<uuid>.tinybot         本地导出或上传前的快照
├─ conversation-<uuid>.md        会话导出
├─ chart-<uuid>.csv              图表数据导出
├─ tinybot-performance.json      诊断包
└─ <uuid>-<name>                 分享用的稳定副本

<cloudFileDir>/
└─ tinybot-backups/
   ├─ tinybot-config-<设备ID>-<13位时间戳>-<uuid>.tinybot   新版配置快照
   ├─ tinybot-device-<设备ID>-<13位时间戳>-<uuid>.tinybot   旧版完整快照
   ├─ tinybot-latest.tinybot     旧版共享快照
   ├─ tinybot-<13位时间戳>-<uuid>.tinybot   历史备份
   ├─ tinybot-<13位时间戳>-<uuid>.json      旧版 JSON 备份
   └─ *.partial                  未完成的临时文件
```

## 旧版会话 v2 索引与独立会话文件

以下格式只用于说明升级前的数据；迁移后由数据库承载，旧文件保留为副本。

迁移时从清单读取全局配置和会话文件映射。

```json
{
  "version": 2,
  "data": { "config": {}, "extensions": {}, "productivity": {}, "providerProfiles": [], "projects": [], "activeThreadId": "" },
  "threads": [{ "id": "<会话ID>", "file": "<uuid>.json" }]
}
```

- `data` 保存全局配置、扩展设置、助手资料、服务列表与项目；`threads[]` 只保存会话 ID 与文件名的映射，会话内容在独立文件里。
- 清单文件名必须匹配 `^[a-zA-Z0-9-]+\.json$`，加载时还要求文件内的 `id` 与清单一致；损坏时报“会话索引损坏，原文件已保留”，不会覆盖。
- 没有 `sessions-v2/index.json` 时，迁移直接读取旧的 `tinybot-v1.json`。
- 会话消息按用户/助手成对校验，工具步骤同时校验状态、参数上限与预览快照；加载时会把状态为 `generating` 的回答改为 `stopped`，并中断遗留的 `running` 调用。

## 旧版用量账本

| 文件 | 内容 |
| --- | --- |
| `usage-records/index.json` | `{"version":1,"pages":N}`，只记录页数 |
| `usage-records/<n>.json` | 第 n 页，最多 256 条请求用量 |

- 记录按请求 ID 去重，后写入的覆盖先写入的；加载时如果内存中已有同 ID 记录，以内存版本为准。
- 迁移时优先读取分页账本，缺少分页清单时读取 `usage-ledger.json`。之后每条用量记录独立存入数据库。
- 账本没有条数上限，也没有清理入口；v4 备份包含用量记录，恢复按请求 ID 合并，本机已有记录优先。
- 会话步骤里保留当轮用量快照，全量统计与筛选以这份账本为准。

## 附件与图片

- 图片导入时按最长边缩到 1600 px、JPEG 质量 85，压缩后超过 4 MB 直接拒绝；原图上限 20 MB、8000 万像素。图片保存在 `attachments/<id>.jpg`，模型请求前再编码成 data URL。
- 文本、PDF、DOCX、XLSX、PPTX 不再提前抽取或改写：导入时按原字节复制，绑定到消息时再复制到工作区 `attachments/<附件ID>/<文件名>`。读取时按需解析，PDF 没有文字层的页面使用端侧 OCR。
- 预览截图、网页批注、手绘示意都走同一条图片保存路径，写入 `attachments` 并作为附件记录引用。
- `view_image` 另存一份最长边 1600 px 的 JPEG 副本到 `attachments`，作为工具回执的视觉证据；它不改变源文件，也不进入消息附件列表。
- 每条消息最多 10 个附件；恢复时要求字节数与记录中的 `size` 一致，缺失或不一致直接拒绝。
- 代码里没有按会话回收附件的路径：删除会话只移除索引与消息，附件文件与工作区原件仍保留，可在“存储空间”中按分类查看。

## 工作区

- 路径为 `workspace/<workspaceId>`：普通会话用会话 ID，项目会话用项目的稳定 `workspaceId`（新建时为 `project-<uuid>`）。目录在首次进入会话或创建项目时建立，已有会话启动时自动补建。
- 工作区工具只能读写该目录内的相对路径，拒绝符号链接与越界；写入通过 `.tinybot-<uuid>.tmp` 临时文件和重命名完成，列表会过滤这类内部项。
- `.tinybot-review/` 保存被修改文件的原始基线（`{path, existed, content}`，私有文件名用 URL 编码后的相对路径）。共享文件的备份也在此目录，文件名用 `shared-<URI的SHA-256摘要>.json`，并记录 `sourceUri` 绑定原文件，避免挂载改名或替换后误用。写入无需确认保留；已有文件备份可通过文件页“更多操作”菜单恢复或导出，成功恢复后对应基线删除。这些本地备份元数据不进入普通工作区备份。
- `generated-images/` 保存 `image_gen` 每次调用生成的图片，文件名是随机 UUID 加扩展名。写入前会在右下角绘制“AI生成”标记，并在 PNG iTXt、JPEG APP1 或 WebP XMP 中写入 TC260 AIGC 字段（`Label`、`ContentProducer`、`ProduceID`、`ReservedCode1`、`ContentPropagator`、`PropagateID`、`ReservedCode2`）。它们是普通工作区文件，可浏览、分享、导出、被再次修改引用，也会随完整备份保存；重复调用不会覆盖旧版本，删除需要手动进行。
- 旁聊与主会话使用同一个 `workspaceId`（项目会话用项目目录，普通会话用主会话 ID），因此旁聊只能读取主会话工作区，不产生独立目录。旁聊作为一条带 `sideChatContext` 的会话记录存入数据库，不出现在会话列表中；删除主会话会一并删除它的旁聊。
- `mini-apps/` 保留已下线小程序的页面、版本历史与用户原始文件，仍随完整备份保存。
- 删除会话不删除工作区；项目在当前版本只有创建与编辑，没有删除入口。卸载应用或清除应用数据才会删除这些文件。
- 单个工作区及备份的容量、索引和文件数量不设应用固定上限，二进制内容分块读写，实际受设备内存和存储约束。

## 备份文件

新版配置备份使用 `tinybot-harmony.config.v1`，数据设备间传输不生成整包。以下为完整备份的格式和旧版恢复规则。

- 本地完整备份和旧版完整云备份使用 `tinybot-harmony.backup.v4`，沿用 v3 的 `TINYBOT3` 容器，可读 v3 归档和旧 v1/v2 JSON。索引包含 `data`、`attachments`、`files`、可选设备偏好与用量记录。`bytes` 字段在 v3/v4 中是十进制 blob 下标字符串，在 v1/v2 中是 Base64。
- 只保留小程序、原会话已删除的工作区也会进入备份：快照记录这些工作区，并保留 v1/v2 小程序清单、版本历史、正式数据、迁移前数据与试用文件；恢复时按独立工作区重建，已有工作区以本机数据为准。
- 快照保留非敏感配置，清空公开凭据别名，需要凭据的服务在公开部分停用；加密载荷保留原始配置与密钥。恢复时匹配本机服务、重建安全存储别名并修复卡片引用；本机已有密钥优先。
- 云目录固定为 `<cloudFileDir>/tinybot-backups`。新备份写入唯一的 `.partial` 文件，落盘后提升为独立版本。列表按版本时间排序，也识别旧共享快照和时间戳备份。
- 本地导出先在 `cacheDir/backup-<uuid>.tinybot` 生成完整归档，再复制到系统文件选择器指定的位置，并清理临时文件。
- 新备份及旧 JSON 导入均不设应用固定容量或文件数量上限。华为云空间每个账号只保留一份配置备份。新备份上传并校验成功后，自动删除其他设备的旧配置和所有旧版完整备份、冲突副本。WebDAV 按设备保留最近 3 份配置版本。
- 恢复会跳过相同会话版本，并将有差异的同 ID 会话另存为副本。新附件分配新 ID，新项目使用新的物理目录，已有项目保留本地名称、指令与文件。

v3 容器依次包含 8 字节 ASCII `TINYBOT3`、4 字节小端无符号索引长度、UTF-8 JSON 索引 `{metadata: string, sizes: number[]}`、按序连续保存的原始文件字节和 32 字节 SHA-256。`metadata` 是备份 envelope 的 JSON 字符串。摘要覆盖从文件头到最后一个文件的所有字节，摘要自身除外。读取时按块校验总长度和整包摘要，并记录每个文件块的偏移和校验值。校验通过后，仅将需要恢复的文件块暂存到 `cacheDir/restore-<uuid>/`，并再次核对该文件块的校验值。本地手动导入在用户确认后开始暂存。完成、取消或失败后清理暂存目录。文件没有压缩，对话和文件没有加密。

envelope 的可选 `protectedKeys` 区域为 `{version:2,salt,iv,ciphertext}`，二进制字段以 Base64 编码。PBKDF2-HMAC-SHA256 使用 `tinybot-backup-openid-v2:` 加当前账号 OpenID、随机 16 字节盐、600000 次迭代派生 32 字节 AES 密钥；AES-256-GCM 使用随机 12 字节 IV、固定 AAD `tinybot-provider-keys-v2`，16 字节认证标签附在密文末尾。加密载荷保存模型配置和密钥，以及备份范围内的搜索、MCP、邮箱等连接凭据。完整备份还可保存 API 卡片和反馈身份凭据。恢复时会验证服务地址。解密发生在原始文件解包前，OpenID 不写入备份。无加密区的旧备份仍可恢复；不支持开发阶段的密码加密格式。

这是基于账号标识派生的加密：同一应用、同一 OpenID 可跨设备解密，但 OpenID 不被视为独立的保密密钥，持有 OpenID 与备份即可派生密钥。其保护边界依赖账号标识和云空间的访问控制，不等同于用户独立密码或系统托管随机密钥。

## 诊断日志

- 开发者模式开启采集后，性能事件与运行日志按批追加到 `performance-current.jsonl`；单文件约 4 MiB 时轮转为 `performance-previous.jsonl`，只保留当前与上一份。
- 每批约 5 秒写入一次，进程异常退出可能丢失最后一批，不是同步崩溃日志。
- “停止并导出”生成 `cacheDir/tinybot-performance.json`（schema 2，含统计、事件、两份日志与 traceEvents）；CPU Profile 单独写到 `<app filesDir>/tinybot-cpu.json`。
- “清除诊断数据”停止采集，删除两份 JSONL、导出包与 CPU Profile，并清空内存统计。关闭采集不会删除已写入的文件。
- 日志只含白名单字段，不含密钥、URL、工具参数、文件路径或系统堆栈；Debug/Info 在关闭采集时不落盘，Warn/Error 仍进入系统 HiLog。

## 容量与配额

| 对象 | 上限 | 依据 |
| --- | --- | --- |
| 单份云备份或本地导出 | 无应用固定容量或数量上限，受设备资源约束 | 写入失败保留旧云备份；不会发布部分文件 |
| 单个工作区 | 没有应用级上限 | 只受设备存储限制 |
| 单条消息附件 | 10 个 | 导入与记录校验共用同一上限 |
| 单张图片 | 原始 20 MB、8000 万像素；保存后 4 MB | 最长边缩到 1600 px、JPEG 质量 85 |
| 图片生成 | 输入参考图与输出图片各最多 16 MiB | 参考图最多 4 张；输出只接受 PNG/JPEG/WebP，写入前附加“AI生成”标记与 XMP 元数据 |
| 单份文档 | 无应用级大小上限 | 按原字节复制；读取预算由文本分页控制 |
| 会话记录 | 没有应用级条数上限 | 长文本按块存入 ArkData |
| 用量账本 | 没有条数上限 | 每页 256 条，按需追加 |
| 诊断日志 | 每份约 4 MiB，保留两份 | 约 5 秒一批，超出时轮转 |

## 生命周期与清除

| 路径 | 写入时机 | 清除方式 | 进入备份 |
| --- | --- | --- | --- |
| `tinybot.db` | 任何会话、配置或用量提交 | 清除应用数据；密钥不可用时改用恢复库 | 是 |
| `sessions-v2/`、`usage-records/` | 旧版版本写入；新版只在迁移时读取 | 升级后原样保留，随应用数据清除 | 否 |
| `attachments/*` | 导入附件、截图、批注、手绘 | 无自动回收，随应用数据清除 | 是 |
| `workspace/<id>/*` | 文件工具写入、文件页编辑 | 删除会话不清理；随应用数据清除 | 是 |
| `workspace/<id>/attachments` | 附件绑定到消息时复制原件 | 删除会话不清理；随应用数据清除 | 是 |
| `workspace/<id>/generated-images` | `image_gen` 成功后写入 | 无自动回收；随应用数据清除 | 是 |
| `workspace/<id>/mini-apps` | 旧版小程序页面、版本和用户数据 | 升级保留原件 | 是 |
| `workspace/<id>/.tinybot-review` | 首次修改文件前 | 恢复原版后删除，或随应用数据清除 | 否 |
| `tinybot-backups/*.{tinybot,json}` | 手动备份 | 单份删除或系统清理 | — |
| `performance-*.jsonl` | 开发者模式采集期间 | 清除诊断数据 | 否 |
| `cacheDir/*` | 导出、分享、诊断包 | 系统缓存回收或清除诊断数据 | 否 |

## 代码入口

| 路径 | 职责 |
| --- | --- |
| `entry/src/main/ets/model/ConversationStore.ets` | v2 清单、独立会话文件、原子提交与旧版迁移 |
| `entry/src/main/ets/model/WorkspaceStore.ets` | 工作区根目录、目录创建与校验 |
| `entry/src/main/ets/model/Workspace.ets` | `workspaceId` 到目录名的推导 |
| `entry/src/main/ets/services/UsageLedger.ets` | 用量分块、清单与旧账本迁移 |
| `entry/src/main/ets/services/Attachments.ets` | 附件保存、导入、压缩、图片检查副本与读取上限 |
| `entry/src/main/ets/services/Backup.ets` | 快照打包、脱敏、恢复与本地导出 |
| `entry/src/main/ets/services/CloudBackup.ets` | 云目录、上传状态、下载与单份删除 |
| `entry/src/main/ets/services/NativeWorkspaceFiles.ets` | 工作区写入、版本哈希与修改基线 |
| `entry/src/main/ets/services/DeveloperDiagnostics.ets` | 诊断日志轮转、导出与清除 |
| `entry/src/main/ets/services/NativeActions.ets` | 分享副本与本地导出临时文件 |
| `entry/src/main/ets/services/ImageGenerationTools.ets` | 生成图片写入工作区 `generated-images/` |
| `entry/src/main/ets/services/GeneratedImageLabel.ets`、`model/GeneratedImageMetadata.ets` | “AI生成”标记与 XMP AIGC 元数据写入 |
| `entry/src/main/ets/services/DesktopLayoutPreferences.ets` | `tinybot-ui` 中的分栏键读写 |
