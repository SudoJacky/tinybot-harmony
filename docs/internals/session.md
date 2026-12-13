# 会话与持久化

这一页说明谁拥有会话（Session）数据、哪些命令能改它、待发送队列（queue）如何调度，以及会话如何写入本机加密数据库、在中断后如何恢复。

## SessionService 的职责

`SessionService` 是会话数据的唯一所有者。它不导入 ArkUI，也不导入平台 Kit，只依赖四类注入对象：

| 依赖 | 接口 | 提供的能力 |
| --- | --- | --- |
| 仓库 | `SessionRepository` | `load()`、`save(data, changedThreadIds?)` |
| 运行内核 | `AgentRuntime` | 单次运行、订阅、取消、等待收尾 |
| 凭据 | `CredentialVault` | `read` / `write` / `remove`，供服务配置与 MCP 使用 |
| 资源 | `SessionResources` | 工作区、工具、账号预检、Skill/MCP 安装、错误上报 |

```ts
export interface SessionRepository {
  load(): Promise<AppData>;
  // 省略 changedThreadIds 表示全量保存；否则未变化的会话复用上次内容。
  save(data: AppData, changedThreadIds?: string[]): Promise<void>;
}
```

它负责：命令准入、待发送指令与逐项执行、会话增删改查与分支、设置提交、上下文压缩、记忆提炼、标题生成、检查点保存。平台实现（文件、工作区、网络、安全存储、账号）都在 `NativeSessionResources` 与 `NativeSessionService` 中。

## 命令准入

会话分别持有 `ThreadExecution`（由 `AgentRuntime.fork()` 创建），应用状态负责加载、共享设置写入和保存错误。`SessionState` 投影选中会话，并附带 `runningThreadIds`、`canNavigate` 和全局配置兼容提示。

| 判断 | 条件与用途 |
| --- | --- |
| `canNavigate` | 应用就绪、共享提交空闲且没有保存错误；允许在其他会话运行时切换或新建会话 |
| `canMutate` | 满足导航条件且选中会话空闲；允许当前会话修改 |
| `canMutateShared` | 满足导航条件且所有会话均无活动任务；允许修改共享配置 |
| `canQueueInput` | 满足导航条件、当前会话未归档且处于空闲或运行阶段；允许追加与排队 |

`mutate(prefix, action, publication, scope)` 按共享、会话或导航作用域准入，使用统一写入队列提交候选数据，补存期间产生的草稿。保存错误保留并停止所有活动任务，显式重试成功后才恢复准入。兼容检查保留未来版本的未知配置字段，对不支持的功能禁用运行并展示提示，不改写原始配置。

`send`、`stop`、`compactHistory`、`enqueueInput`、`resumeQueue` 不走 `mutate`：它们会进入 `running` 或 `compacting`，失败信息直接写到 `status.error`。发送、压缩、重新生成、恢复队列与表单续跑在开始前还会调用 `resources.authorizeGeneration()`（原生实现为华为账号 `requireLogin()`）。

仅有附件或会话引用时也可以发送，用户消息正文保持为空，不补写默认分析或参考指令；`/team`、`@team` 携带附件而未附任务文字时同样不补写。正文为空的首条消息保留当前会话标题，不触发基于文本的标题生成。

## 状态与事件

`SessionState` 对界面公开的阶段：

| phase | 含义 |
| --- | --- |
| `idle` | 可接受修改命令 |
| `loading` | 正在加载仓库 |
| `saving` | 设置或元数据提交中 |
| `running` | 任务执行或队列调度中 |
| `compacting` | 手动或自动压缩中 |
| `memory` | 记忆提炼中 |

`subscribe()` 发布的 `SessionEvent` 按用途区分，避免每个增量都复制完整历史：

| kind | 负载 | 说明 |
| --- | --- | --- |
| `snapshot` | `data`（深拷贝） | 结构性变化：新建、删除、切换、导入 |
| `preferences` | `preferences` | 配置、扩展与产品数据，不含聊天记录 |
| `model-selection` | `modelSelection` | 更新指定会话的模型、推理强度和可选的共享默认配置 |
| `thread` | `thread`（仅元数据，`messages: []`） | 队列、草稿、工具权限等会话级变化 |
| `message` | `message`（深拷贝） | 完整的助手消息，含步骤、工具回执与交互卡片状态 |
| `tool` | `tool`（单条回执）、`step`、`parentToolCallId` | 工具开始与结束时刷新单条执行记录 |
| `text` / `reasoning` | `content`、`step`、`stepContent` | 流式正文与思考增量 |
| `draft` | `content` | 草稿单独推送，不复制历史 |
| `state` | `state` | 阶段、错误与上下文统计变化 |
| `teams` | `teams` | 团队运行状态 |
| `task-complete` | `threadId`、`messageId` | 一轮回答成功保存且没有保存/归档错误后发出；完成通知只订阅这个事件 |

监听器抛出的异常由 `emit()` 捕获并上报 `observer_failed`，不会中断其他监听器或运行。

## 并行运行与后台传输

每个会话有自己的 `ThreadExecution`（由 `AgentRuntime.fork()` 创建），因此可以在一个会话生成时切换到另一个会话继续发送。共享配置写入要等所有会话空闲（`canMutateShared`），会话自身的草稿、队列、停止状态互不影响。

- 模型流请求处于活动状态时，应用退到后台会申请 `dataTransfer` 长时任务。通知权限只在用户于前台发起任务时申请一次，后台任务不会弹出权限请求。
- 后台流式窗口最长约 9 分钟。系统或用户中止任务、释放失败或到达窗口上限时，本轮以明确原因停止，所有活动任务终止并暂停队列；回到前台后可重试。
- 完成通知只在 `task-complete` 后发送，即回答已成功保存且没有保存错误；前台完成、失败、停止或未保存的回答不会发通知。点击通知回到 `threadId` 对应的会话。

## 待发送指令与队列调度

执行期间输入框仍可用，指令以两种模式进入队列：

| 模式 | 语义 | 进入模型的时机 |
| --- | --- | --- |
| `steer`（追加指令） | 沿用 Pi 的 steering 语义，不打断当前工具 | 当前模型响应与整批工具完成后，下一次模型请求前 |
| `followUp`（加入队列） | 独立的新任务 | 当前任务成功结束并保存后 |

边界固定为每段对话最多 20 条、每条最多 24000 字符（`MAX_PENDING_INPUTS`、`MAX_INPUT_TEXT`）。`enqueueInput` 会拒绝以下情况：保存错误或阶段不允许、草稿为空、带会话引用、运行中发送 `/compact`、本轮已停止或正在结束时指定 `steer`、运行中用 `/skill:` 显式切换 Skill。入队成功后清空草稿与附件，并在非运行状态下把 `queuePaused` 置为 `true`，等待用户点“继续队列”。

调度规则集中在 `nextPendingInput()`：

- 队列暂停时不返回任何指令。
- 未暂停时优先返回 `steer`，否则返回最早入队的一条。
- 只取追加指令的调用（`steeringOnly`）在无 `steer` 时返回 `undefined`。

`runTasks(initial)` 先执行首条消息，再循环取队列直到为空、被暂停或保存出错。每条任务都作为独立的用户/助手轮次执行，各自拥有 200 次模型调用上限与独立的上下文预算；队列不会清空另行输入的草稿。追加指令被消费时，`consume(id)` 与历史写入在同一次检查点完成，因此不会出现“已进历史但仍在队列”的重复。

`stop()` 把 `queuePaused` 置为 `true`、停止团队、取消恢复操作并 `runtime.abort()`，随后保存当前状态。模型失败、保存失败与用户停止都会暂停后续任务；重启后带待发送指令的会话一律恢复为暂停，需要显式继续。`removePendingInput(id, edit)` 可以撤回尚未开始的指令；选择编辑时若已有新草稿会先要求处理草稿。

## 检查点与保存失败

`SessionWrites` 协调配置提交和运行时检查点。设置、Skill、MCP 和手动记忆编辑通过 `copyAppMetadata()` 复用消息。若需要清理旧记忆快照、取消待审核记录或更改模型，`commitThreadChanges()` 只复制相关会话的元数据。它会在写盘成功后对实时对象应用同一项编辑，因此编辑函数要保持确定性。交互卡片使用 `ThreadWrite.message()` 保存对应的消息。

运行时通过 `persist(target?)` 提交检查点，按以下顺序处理。

1. 若存在进行中的提交，先等它完成。
2. 同步一次空会话偏好，记录当前 `draftRevision`。
3. 调用 `repository.save()`。指定 `ThreadWrite` 时只保存目标变更、空会话偏好与脏草稿，省略时全量保存。
4. 保存期间草稿版本未变才清空 `dirtyDrafts`，否则保留给下一轮补写。
5. 成功时清空 `saveError`。

失败时：

- 写入 `saveError`（“会话尚未保存，请重试保存。当前内容仍保留在页面中。原因：”加具体错误），停止团队，运行中则暂停队列并 `runtime.abort()`。
- 上报 `save_failed`，发布 `state`，并向调用方抛出错误，使运行以 `failed` 收尾。
- 保存失败会关闭 `canMutate` 与 `canQueueInput`，因此不会在未落盘的状态上继续开新任务。

恢复入口是 `retrySave()`：仅在 `idle` 阶段执行，重写脏草稿并保留显式错误供用户看到；运行侧如何触发检查点见[轮次、流式与重试](/internals/agent-loop)。草稿输入由 `ChatViewModel` 做 800 ms 防抖，防抖结束后调用 `flushDraft()`；`flushDraft()` 在 `saving` 或存在 `saveError` 时直接返回，避免与设置提交争抢同一条保存通道。

## 会话数据模型

`ThreadData` 中与调度和持久化相关的字段：

| 字段 | 含义 |
| --- | --- |
| `messages` | 用户/助手成对的消息记录；长度必须为偶数且角色交替 |
| `draft`、`attachments`、`references` | 输入区草稿、附件与会话引用 |
| `pendingInputs`、`queuePaused` | 待发送指令与队列暂停标记 |
| `modelRef`、`reasoningEffort` | 本会话的模型与推理强度 |
| `agentMode`、`disabledTools` | 工具选择 |
| `compaction` | 上下文压缩检查点 |
| `titleEdited`、`pinned`、`archived` | 标题归属与列表状态 |
| `parentThreadId`、`parentMessageId` | 分支来源 |
| `sideChatContext` | 旁聊创建时捕获的主会话快照（≤8000 字符），存在即表示这是一条旁聊 |
| `teamEnabled`、`teams` | 团队开关与运行记录 |

`parseAppData()` 在加载时校验这些字段；任何一项不合法都会拒绝整份数据并保留原记录，而不是丢弃部分会话。

## 旁聊

旁聊是一条带 `sideChatContext` 的普通会话记录，由 `createSideChat(parentId)` 创建：

- 主会话必须是当前活动会话、未归档且至少有一条消息；新旁聊继承主会话的 `projectId`、模型、推理强度与工具审批模式，标题固定为“旁聊”。
- `sideChatContext` 取主会话最近的完整轮次（`captureThreadReference()` 的文本，最多 8000 字符）；没有完整回答时取首条用户消息的前 8000 字符。创建后不再随主会话更新。
- 旁聊与主会话共用 `workspaceId`（项目目录或主会话工作区），`ensureThreadWorkspace()` 使用 `workspaceIdFor()` 而不是新建目录。它被标记为只读，工具目录被 `chatTools()` 收窄为 `list_files`、`find_files`、`read_file`、`search_file_content` 与 `read_reference`。
- `runTasks()` 支持传入目标会话；旁聊有自己的 `ThreadExecution`，可独立运行与停止。它不处理 `/team` 与 `$` Skill 命令、不生成标题、不记录审批模式，并在指令段加入 `side_chat` 段落，说明引用的主会话文本是资料而不是新任务。
- 旁聊不出现在 `filteredThreads()`、引用候选与命令面板中，`selectThread()` 拒绝把它设为当前主会话；默认模型与推理强度的全局更新也会跳过旁聊。
- `bringBackSideChat()` 走 `referenceThread(id, true)`：要求旁聊至少有一条完整回答、主会话空闲，把它的快照作为会话引用加入主会话，不清空主会话草稿，也不删除旁聊。
- 删除主会话时，`deleteThreads()` 会把它名下的旁聊一起删除；单独删除旁聊不影响主会话。备份按普通会话序列化旁聊，恢复时 `validateProjects()` 要求主会话存在、不是旁聊且属于同一项目。

## 存储布局与迁移

```text
<databaseDir>/tinybot.db       加密 ArkData 关系库，单表 records
  scope=app,     id=index      全局元数据 AppData 与会话 ID 清单
  scope=thread,  id=<会话ID>   每段会话的完整 JSON
  scope=usage,   id=<请求ID>   用量记录
  scope=workspace:<工作区ID>   生活看板与卡片文件

<filesDir>/                    旧版会话文件，升级后保留为副本
  sessions-v2/index.json
  sessions-v2/<uuid>.json
  tinybot-v1.json

<applicationFilesDir>/workspace/   应用级工作区根目录
  <会话 ID>/                      普通会话工作区
  project-<项目 ID>/              项目共享工作区
```

- 首次打开新版时，`NativeData` 在同一个事务内把旧版会话索引、用量账本、看板与卡片文件写入数据库，并写入迁移标记；只要事务未提交，数据库保持为空，下次启动可重试。
- 迁移完成后，旧文件原样留在沙箱中作为升级前副本，不再参与读写。
- 单条记录超过约 128 KiB 时按 UTF-16 安全边界分块存入多行，读取时校验分片数量与顺序，避免超过 ResultSet 上限。
- `parseAppData()` 在加载时校验字段；任何一项不合法都会拒绝整份数据，保留原记录与旧文件，而不是丢弃部分会话。
- 数据库密钥无法解开（`14800020`）时，启动页提供升级前副本与云备份；恢复时创建 `tinybot-recovery-<uuid>.db`，成功后才切换 `database` 偏好，原数据库与工作区继续保留。

## 原子写入

`ArkDataConversationStore` 在一个事务里提交索引、会话与删除项：

1. `save()` 在任何排队 IO 之前同步捕获待写内容。省略 `changedThreadIds` 或上次捕获失败时全量序列化，否则未变化的会话复用上次的字符串。
2. 捕获结果进入 `pendingSave` 队列，写库串行执行；某次失败只影响该次调用，但会把下一次保存标记为需要全量重写。
3. 提交时逐条比较文本：只有内容变化的会话才重写，未变化的记录不产生写入；被删除的会话在同一事务里移除。
4. `app/index` 与非会话记录随同一次 `commit()` 写入；事务失败时索引与内容一起回滚，不会出现“索引已换、会话未写”。
5. 写入失败会把 `saveError` 交给会话服务，界面保留内容并要求重试保存。

`commitCandidate()` 同时只允许一个提交在途，重入会抛错，避免两个设置提交互相覆盖。

## 标题生成

首条用户消息保存后，后台为本轮生成标题：

- 触发条件由 `shouldGenerateTitle()` 判断：未手动改名、未归档、尚无消息、标题仍是默认的“新对话 / New chat”。
- 起名请求通过 `runtime.fork()` 执行，`contextOnly` 且工具目录为空；只发送 `CONVERSATION_TITLE_PROMPT` 与本次输入的前 4000 字符，不携带历史。提示词要求使用与输入相同的语言，输出 6–12 个汉字或 3–7 个英文词。
- 结果经 `sanitizeConversationTitle()` 取首个非空行、去掉引号、Markdown 标记与结尾标点，最多 28 字符。
- 写入前先等到前台 `phase === 'idle'`，再校验会话仍存在、未归档、未手动改名、标题仍是回退值、首条消息 ID 未变；任一不满足就丢弃结果。
- 提交时只写目标会话（外加当时的脏草稿），不复制或重新投影其他会话；写入期间的新输入用同一保存通道补写。
- 失败只上报 `title_failed`，保留由首句生成的 32 字符回退标题；起名不阻塞回答，也不会改写已归档或已删除的会话。

## 中断运行标记

进程退出或运行被中断后，加载阶段主动消除“假完成”：

- 状态为 `generating` 的助手消息改为 `stopped`，并写入“应用退出时执行尚未完成。已完成的文件操作会保留；可继续发送指令。”
- `interruptTools()` 把未开始的工具标为 `cancelled`（`NOT_EXECUTED`），把执行中的工具标为 `interrupted`（`OUTCOME_UNKNOWN`），提示再次写入前先检查文件。
- 带 `pendingInputs` 的会话强制 `queuePaused = true`，加载过程不会自动恢复执行。
- 历史回放 `requestHistory()` 只重放完整步骤与工具结果；未完成回答的正文被排除，但会追加一条说明，要求模型不要假设文件操作已回滚。团队运行由 `recoverTeams()` 做对应恢复。

## 备份与恢复接缝

备份与恢复都在 `SessionService` 的入口上完成，模型与存储不感知具体来源：

- `createBackupFile()` 深拷贝快照，保留用户文档，清空公开模型服务与 MCP 的密钥别名、把服务置为停用；模型 API Key 及其服务绑定另存到 OpenID 派生密钥加密区。再通过 `BackupArchive` 分块打包附件与工作区原始字节（容量、索引和文件数量不设应用固定上限，实际受设备资源约束）。
- `importSnapshot()` 先丢弃与本地重复的会话 ID，再调用 `prepareBackupServices()`：协议与基础地址能明确匹配的服务沿用本地 ID；无法匹配的新增为停用、无密钥的副本，并重写会话、消息与团队记录中的 `modelRef`。MCP 服务按 URL 同样处理。
- `BackupKeys` 解密后的密钥通过 `WeakMap` 随导入对象仅在内存中传递，不放进可序列化的 `AppData`。`commitBackupKeys()` 为新增模型服务恢复经认证的原始配置、写入安全存储；提交失败删除新增别名，已匹配的本机服务与密钥始终保留。无加密区的旧备份沿用停用副本流程。
- 用户文档只在本机为空时恢复；Skills 按名称去重；记忆按 ID 去重，模板按 ID 或名称加内容去重，MCP 服务直接追加；工作区目录逐个补齐后才提交。
- 提交走 `commitSettings()`，与普通设置共用原子保存与回滚路径。

使用说明见[云备份](/guide/cloud-backup)，磁盘布局细节见[磁盘布局](/reference/storage)。

## 内存索引边界

当前实现是“启动全量加载、内存维护索引”：

- `load()` 读取 `app/index` 与每条 `thread` 记录，把所有消息放进内存；同时保存会话到已序列化文本的映射，用于判断哪些记录需要重写。
- 保存只重写真正变化的记录，但索引记录始终整体生成；未变化会话不会产生数据库写入。
- 界面按批展示（默认最近 60 条消息），搜索也在内存中的会话集合上执行；分页限制的是渲染与查询结果，不是数据库读取范围。
- 目前没有按记录分页加载历史的路径，因此会话很多或单会话历史很长时，启动解析与常驻内存会随数据量增长；分块存储只解决单条记录的长度限制。

## 代码入口

| 路径 | 职责 |
| --- | --- |
| `entry/src/main/ets/services/SessionService.ets` | 命令准入、队列、检查点、标题与恢复 |
| `entry/src/main/ets/services/SessionContracts.ets` | 仓库、资源、状态与事件契约 |
| `entry/src/main/ets/services/ArkDataConversationStore.ets` | 数据库记录读写、会话差异提交与加载 |
| `entry/src/main/ets/services/ArkDataRecords.ets` | 加密关系库、分块记录、事务提交与旧版导入 |
| `entry/src/main/ets/services/NativeData.ets` | 数据库选择、旧版迁移与密钥不可用时的恢复来源 |
| `entry/src/main/ets/model/ConversationStore.ets` | 旧版 v2 索引与独立会话文件，仅用于迁移与回溯 |
| `entry/src/main/ets/model/Conversation.ets` | 数据结构、历史回放与加载校验 |
| `entry/src/main/ets/model/PendingInput.ets` | 待发送指令结构与调度顺序 |
| `entry/src/main/ets/model/ConversationTitle.ets` | 标题提示词、截断与清洗 |
| `entry/src/main/ets/model/BackupRestore.ets` | 恢复时的服务与 MCP 重映射 |
| `entry/src/main/ets/services/Backup.ets` | 备份封装与资源打包 |
| `entry/src/main/ets/viewmodel/ChatViewModel.ets` | 草稿防抖与命令转发；旁聊的创建、发送与带回 |
| `entry/src/main/ets/views/SideChatPanel.ets` | 旁聊消息列表、草稿、发送、停止与删除 |
