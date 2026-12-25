# 模型服务与上下文

第一次连模型时，先准备好服务商给你的 API Key，再到「设置 → 模型与服务」添加服务。平常在聊天标题下方点模型名就能切换。这一页也能帮你查余额，或弄清楚一段聊天太长时，模型还能读到哪些内容。

## 服务与预设

**设置 → 模型与服务** 列出所有已保存的服务配置，每条显示协议、模型数量，停用的标为“已停用”。底部有 **添加模型服务** 与 **模型分工与能力**。

| 服务 | 协议 | 默认服务地址 | 预设模型（首项为默认） |
| --- | --- | --- | --- |
| DeepSeek | chat-completions | `https://api.deepseek.com` | `deepseek-flash`、`deepseek-v4-pro` |
| DashScope · 阿里云百炼 | chat-completions | `https://dashscope.aliyuncs.com/compatible-mode/v1` | `qwen-plus`、`qwen-max`、`qwen-turbo` |
| OpenAI | chat-completions | `https://api.openai.com/v1` | `gpt-4.1` |
| OpenAI Responses | responses | `https://api.openai.com/v1` | `gpt-4.1` |
| Google Gemini | gemini | `https://generativelanguage.googleapis.com/v1beta` | 需手动填写 |
| Z.ai · 智谱 | chat-completions | `https://open.bigmodel.cn/api/paas/v4` | `glm-5.3`、`glm-5.3-flash`、`glm-5.2` |
| Kimi | chat-completions | `https://api.moonshot.cn/v1` | `kimi-k3.1-pro`、`kimi-k3` |
| MiniMax | chat-completions | `https://api.minimax.cn/v1` | `MiniMax-M3.1-Flash` |
| Xiaomi MiMo | chat-completions | `https://api.xiaomimimo.com/v1` | `mimo-v2.6-flash`、`mimo-v2.6-pro` |
| 火山引擎 · 方舟 | chat-completions | `https://ark.cn-beijing.volces.com/api/v3` | `doubao-seed-2-1-lite-260915`、`doubao-seed-2-1-pro-260915` |
| Anthropic | anthropic-messages | `https://api.anthropic.com/v1` | 需手动填写 |
| Ollama | chat-completions | 需填写手机可访问的服务器地址 | 需填写服务器上已安装的模型 |
| 自定义兼容服务 | chat-completions | 需填写 HTTPS 地址 | 需手动填写 |

在 **添加模型服务** 中，还可以选择中转和订阅渠道。下表中的预设都使用 Chat Completions。点 **获取 API Key** 打开对应平台，在 Tinybot 中填入该平台签发的密钥。使用中转服务时，保留模型 ID 中的厂商前缀。

| 渠道 | 默认服务地址 | 默认模型 |
| --- | --- | --- |
| [OpenRouter](https://openrouter.ai/docs/faq) | `https://openrouter.ai/api/v1` | `deepseek/deepseek-v4.1-flash` |
| [硅基流动（中国站）](https://docs.siliconflow.cn/docs/api/chat-completions-post) | `https://api.siliconflow.cn/v1` | `deepseek-ai/DeepSeek-V4-Flash` |
| [Vercel AI Gateway](https://vercel.com/docs/ai-gateway/sdks-and-apis/openai-chat-completions) | `https://ai-gateway.vercel.sh/v1` | `openai/gpt-5-mini` |
| [OpenCode Go](https://opencode.ai/docs/console/go/) | `https://opencode.ai/inference/go/openai/v1` | `glm-5.3-flash` |
| [Command Code](https://commandcode.ai/docs/provider) | `https://api.commandcode.ai/provider/v1` | `deepseek/deepseek-v4.1-flash` |
| [OpenDesign](https://router.open-design.ai/docs/quickstart/) | `https://amr-link.open-design.ai/v1` | `deepseek-v4.1-flash` |

OpenCode Go 面向编程任务，模型权限受工作区隐私设置影响，超额后是否扣除余额取决于工作区设置。Command Code 的 Go 套餐不含 API 权限，请使用支持 API 的套餐或按量余额。OpenDesign 的 API 和应用共用工作区额度。Tinybot 在向 OpenCode Go 和 Command Code 官方接口发送模型请求时会附带稳定的会话 ID，便于服务商对同一对话复用缓存。

预设只是填写入口，不代表账号已经开通对应模型。选择内置预设会带入默认地址与模型，自定义兼容服务保留当前草稿。可保存多份服务配置，每份独立管理协议、地址、密钥、模型列表、上下文窗口与启停状态。每段对话独立选择模型，也可设置新会话默认模型；删除或停用服务后会话会提示重新选择，不自动切换其他服务。

平板与 2in1 上，对话输入区右下角的模型按钮会直接展开模型菜单：按服务分组列出可用模型，当前模型带勾选，模型较多时可在菜单内搜索；选择后立即生效并关闭菜单，草稿、附件和正在生成的回答都不受影响。推理强度仍在输入区的强度芯片中单独调整。手机上仍从标题栏进入“选择模型”页。

四种流式协议对应不同的请求路径与认证方式；图片生成另用四种独立协议，不参与对话流，见[图片生成服务](#图片生成服务)。

| 协议 | 请求路径 | 认证 | 说明 |
| --- | --- | --- | --- |
| `chat-completions` | 基础地址 + `/chat/completions` | `Authorization: Bearer` | 兼容大多数 OpenAI 格式服务；可请求流式用量 |
| `responses` | 基础地址 + `/responses` | `Authorization: Bearer` | OpenAI 新一代接口，system 段落合并为 `instructions` |
| `anthropic-messages` | 基础地址 + `/messages` | `x-api-key` 与 `anthropic-version: 2023-06-01` | Messages 要求 `max_tokens`，应用兜底 4096 |
| `gemini` | 基础地址 + `/models/<模型 ID>:streamGenerateContent?alt=sse` | `x-goog-api-key` | system 合并为 `systemInstruction`，助手角色记为 `model`；模型 ID 需手动填写 |

请求一律以 `stream: true` 发出。兼容选项的实际行为：

- 服务地址末尾的斜杠会被去掉；地址已经包含 `/chat/completions`、`/responses` 或 `/messages` 时不再重复拼接。
- Gemini 只填主机（如 `https://generativelanguage.googleapis.com`）时自动补 `/v1beta`；模型名可带或不带 `models/` 前缀。
- 地址后缀与所选协议不一致时保存失败，提示“服务地址的接口路径与所选协议不一致。”
- Anthropic 只填主机（如 `https://api.anthropic.com`）时自动补 `/v1/messages`。
- 允许显式填写 HTTP 以连接本地或内网模型；界面同时提示 HTTP 未加密，只适用于可信网络。
- 推理内容（`reasoning_content`）随工具步骤保存，并在后续 Chat Completions 请求中回传；OpenAI 与 Ollama 预设不回传该字段，Anthropic 的签名 thinking 块按原顺序回放。

## 自定义端点与模型发现

服务编辑页分“连接”“模型”“高级设置”三段。名称上限 80 字符；模型 ID 每行一个或用中英文逗号分隔，不能为空、不能重复、每个不超过 200 字符。

**获取模型** 会向服务基础地址下的 `/models` 发送 GET 请求。应用按 ID 去重，保留服务返回的顺序，对模型总数和批量添加的总字符数不设固定上限。Gemini 和 Anthropic Messages 会继续获取后续分页。可搜索、全选匹配项，也可以手动粘贴模型 ID。

每页响应最多 8 MiB，连接超时 15 秒，读取超时 30 秒，不跟随重定向。HTTP 状态非 200、列表格式不兼容、分页游标重复或最终列表为空时会明确报错。获取模型时若编辑页没有新密钥，会读取同凭据范围内的已保存密钥。图片协议需要手动填写图片模型 ID。

**高级设置** 中可写服务级上下文窗口，留空表示按模型自动。单模型设置优先于服务设置。

## 图片生成服务

打开 **设置 → 模型与服务 → 图片生成**，选择已启用的服务，填写图片协议和模型 ID。图片请求使用所选服务的 API Key。图片服务地址留空时沿用该服务的基础地址，填写时要求 HTTP/HTTPS、主机和端口一致。

如果需要新的地址或密钥，点 **添加模型服务** 进入服务编辑页。保存新服务后，图片生成页面会自动选中该服务。确认图片设置后再点一次 **保存**。

| 协议 | 请求路径 | 认证 | 备注 |
| --- | --- | --- | --- |
| `openai-images` | 基础地址 + `/images/generations`；带参考图时改为 `/images/edits`（multipart） | `Authorization: Bearer` | 支持透明背景；比例换算为 1024×1024、1536×1024、1024×1536 |
| `gemini-images` | 基础地址 + `/interactions`（只填主机时补 `/v1`） | `x-goog-api-key` | 比例通过 `response_format.aspect_ratio` 传递 |
| `seedream-images` | 基础地址 + `/images/generations` | `Authorization: Bearer` | 比例换算为 2048×2048、2496×1664、1664×2496 |
| `dashscope-images` | 基础地址 + `/services/aigc/multimodal-generation/generation` | `Authorization: Bearer` | 比例写成 `1024*1024` 形式 |

- 图片生成页面使用一个模型 ID，最多 200 字符。
- 图片协议没有上下文窗口、推理强度与模型发现，编辑页不显示这些设置；地址后缀与所选协议不一致时保存失败。
- 图片服务地址只影响图片请求，不会改变聊天服务地址与已有密钥；单独添加的图片服务使用自己的凭据别名。
- 选择 **关闭图片生成** 并保存即可停用 `image_gen`。

想拿一张已有的图给助手修改，或把生成结果保存到系统文件夹，见[生成与编辑图片](/guide/chat#生成与编辑图片)。

## 查询模型服务余额

想知道这个账号还剩多少钱，或者某个 Key 的额度是不是用完了，可以在「设置 → 模型与服务」打开那份模型服务，找到「余额与额度」。

1. 点「余额查询设置」，按服务方的接口选择方式。DeepSeek、OpenRouter、Vercel AI Gateway 和 OpenCode Go 官方预设可用「自动匹配服务地址」。其他中转服务可按站点类型选择 Sub2API 或 New API。
2. 按页面提示填写这类查询需要的信息。如果服务方单独发了查询凭据，填在「余额查询专用凭据」里。有些服务支持自定义查询，需要根据对方提供的接口说明填写同域名的 GET 路径，以及响应 JSON 里对应的金额字段。服务商没有提供查询接口时，可以直接去它的控制台看余额。
3. 点「查询 / 刷新余额」查看结果，改过服务配置要记得点「保存更改」。以后想在生活看板里放一张余额卡片，也先在这里把对应服务的查询配好。

| 渠道 | 查询内容 |
| --- | --- |
| [OpenRouter](https://openrouter.ai/docs/api/api-reference/credits/get-remaining-credits) | 默认显示账户余额和有效赠送余额。组织账户需要管理密钥或管理员创建的密钥，可用专用查询凭据。选择「OpenRouter · Key 额度」可单独查看查询所用密钥的消费限额。 |
| [Vercel AI Gateway](https://vercel.com/docs/ai-gateway/sdks-and-apis/rest-api) | 团队余额、Token Pass 剩余额度和适用的 5 小时额度分别显示。服务暂时读不到的额度会显示为「未返回额度」。 |
| [OpenCode Go](https://opencode.ai/docs/console/go/) | 5 小时、每周、每月分别显示剩余百分比和重置时间。工作区按量余额请到控制台查看。 |
| [Command Code](https://commandcode.ai/docs/resources/usage-limits) | 手动选择「Command Code（实验性）」。显示月度剩余、充值和赠送 credits，以及适用的 5 小时和每周限额。使用的 Alpha 接口可能变更。 |
| [硅基流动](https://docs.siliconflow.cn/docs/release-notes/overview?release=api-service-adjustment-userinfo-endpoint-deprecation)、[OpenDesign](https://open-design.ai/zh/help/faq/) | 目前通过「前往控制台查看余额与额度」在浏览器中查看。 |

「账户余额」由服务商返回，「设置 → Token 用量」统计的是本机发起的请求。比如同一个账号还在电脑上使用，账户余额会受电脑上的消费影响，而手机的用量页只记录手机上的请求。

## 密钥与凭据

- API Key 通过 Asset Store Kit 写入系统安全存储，属性为“设备解锁后可读”且禁止跨设备同步；凭据别名形如 `tinybot-<id>`。
- 凭据属于服务根地址，而不是具体请求格式。协议端点之外的部分（scheme、主机、端口、基础路径）相同即可继续使用原密钥：同一基础地址下切换协议、改名称、改模型或改上下文窗口都会保留密钥。
- 更换域名、端口、HTTP/HTTPS 或基础路径时，输入框会提示“服务基础地址已改变，请重新填写密钥。”，服务保存也要求重新填写。
- 勾选 **无需 API Key**（Ollama 或内网代理）时不写入密钥；自定义服务不会显示“获取 API Key”入口。
- 内置云端服务的密钥区域下方有 **获取 API Key**，在系统浏览器打开对应官方控制台；链接来自预设元数据，不随服务改名改变。
- 保存失败时不会留下半个状态：新密钥写入临时别名，提交失败会尝试删除；旧密钥清理失败会返回“模型服务已保存，但旧密钥清理失败”，而不是宣告成功。
- 删除服务会删除这份配置及其密钥，保留完整对话；使用它的会话需要重新选择模型。

Tinybot 使用密钥向服务商发起请求，工具结果和运行日志里不会显示密钥。做完整备份或配置云备份时，支持的连接凭据会单独加密。换机后登录同一个华为账号才能恢复。[备份与恢复](/guide/cloud-backup)

## 上下文预算

上下文窗口按“单模型覆盖 → 服务覆盖 → 模型默认值”解析，留空即恢复自动值：

| 项目 | 值 |
| --- | --- |
| 通用默认 | 200000 tokens |
| 默认 1M 的模型 | `deepseek-flash`、`deepseek-v4-flash`、`deepseek-v4-flash-vision-exp`、`deepseek-v4-pro`、`glm-5.3`、`glm-5.3-flash`（匹配时忽略大小写与首尾空白） |
| 显式范围 | 8192–2000000 的整数，超出范围保存失败 |

这是客户端预算，不会改变服务端实际支持的窗口。模型规则集中在 `ContextSettings`，同样适用于使用同名模型的自定义代理。

**设置 → 模型与服务 → 模型分工与能力** 里，每个模型可单独设置：

| 设置项 | 默认 | 作用 |
| --- | --- | --- |
| 支持图片输入 | 开 | 允许该模型接收图片附件与截图 |
| 请求流式用量 | 开 | 对支持 `stream_options` 的 Chat Completions 服务请求用量 |
| 推理强度 | 默认 | 按协议与模型提供可选档位；“默认”是本地取值，不会发给服务 |
| 上下文窗口 | 留空自动 | 覆盖服务级与模型默认值，占位文字显示自动取到的数值 |

自动选择模型可分别指定快速任务、深度任务与图片理解使用哪份配置；记忆整理和会话标题也可以分别指定模型。路由只看是否有图片、问题是否超过 1000 字符或命中分析类关键词，未指定时回退当前会话选择，并且不改变会话的手动选择。图片生成始终使用「图片生成」页面中选定的模型。

## 固定限制

以下数值来自代码，没有对应的用户设置入口。

| 项目 | 当前值或行为 |
| --- | --- |
| 自动压缩历史 | 默认开启，上下文占用达到窗口的 75% 时触发。如自动识别的模型输入上限更低，则最迟在达到该上限时触发 |
| 压缩保留近期历史 | `min(20000, 窗口 / 4)` tokens，至少保留最近完整一轮 |
| 压缩摘要 | 单次请求默认最多输出 65536 tokens，受模型输出上限和本次窗口剩余空间限制。返回后检查压缩是否减少上下文用量 |
| 正常回复输出长度 | Chat Completions 与 Responses 不传上限；Anthropic 兜底 4096 |
| 单任务模型调用 | 最多 200 次（`MAX_AGENT_STEPS`），最后一次仍要求工具则停止 |
| 单次响应的工具调用 | 最多 8 个（`MAX_TOOL_CALLS`）；默认并行，批内出现声明为顺序执行的工具时整批依次执行 |
| 单个工具参数 | 最多 96 KiB；代码沙箱工具另有自己的输入口径 |
| 单步推理内容 | 最多 1 MiB |
| 请求重试 | 仅在尚未派发工具时，对明确的临时传输错误或空闲超时重试 2 次，等待 1 秒、2 秒 |
| 图片生成 | 单次一张，生成读取超时 180 秒、连接超时 15 秒；下载超时 60 秒，输入参考图与输出图片各不超过 16 MiB |
| 图片检查 | JPEG 副本最长边缩到 1600 px；原图最多 8000 万像素 |
| 推理强度发送位置 | Chat Completions 用 `reasoning_effort`；Responses 用 `reasoning.effort`；Anthropic 用 `output_config.effort`，部分模型另加 `thinking: adaptive`；Gemini 不提供推理强度档位 |

## 上下文统计与压缩

点击输入框的上下文圆圈打开同一面板，面板分两部分。面板以居中弹层打开，点击遮罩或右上角关闭；内容可滚动到底部，底部会为系统导航条留出空间。顶部卡片以紧凑的已用 / 上限与百分比展示上下文窗口，点击标题可收起或展开分类明细。分段色条的整体长度对应当前占用，颜色按分类估算比例分配；分类行保留原始估算值，不将服务端校准差额归入某一类。剩余空间按窗口上限减去当前占用计算，超出上限时显示 0，顶部百分比仍保留实际超限值。

**上下文构成（估算）** 按实际保留的请求内容分类：

| 分类 | 展开后可看到 |
| --- | --- |
| 系统指令 | 身份与基础指令、运行规则、交互界面指令、用户偏好、Skills、长期记忆、团队指令等段落 |
| 工具定义 | 逐个工具的 schema 估算 |
| 用户输入 | 保留消息按轮次、步骤定位 |
| 助手内容 | 正文、推理内容与工具调用参数分别计 |
| 工具结果 | 具体工具；大结果只计实际发送的预览 |
| 历史摘要 | 已压缩历史的摘要文本 |
| 附件与引用 | 图片按固定值估算，附件路径/说明与会话引用分别计 |
| 消息格式开销 | 每条消息的固定框架与调用 ID 开销 |

输入框中的草稿与待发送的会话引用另计，不计入已发送请求。分类合计是启发式估算，可以展开到指令段或具体工具、轮次步骤；界面明确写“分类按实际保留的内容估算，不是账单”，合计可能与服务端校准的占用不同。生成中展示最近一次请求的内容，空闲时重新估算当前保留内容。

**会话累计用量（服务端报告）** 独立展示当前会话所有聊天轮次的请求次数、输入、输出、缓存读取、缓存写入与推理。口径为：

- 只累计当前会话保存的聊天记录，不受消息分页或上下文压缩影响，切换会话随之切换。
- 缓存属于输入、推理属于输出，不重复相加。
- 未报告显示“未报告”，部分上报标记“（部分）”。
- 标题生成、记忆提取、上下文压缩与团队员工的请求不计入这里，完整统计在 **设置 → Token 用量**。

**压缩** 有两个入口：面板底部的 **压缩较早对话**，或在输入框发送 `/compact`（不接受参数，必须在当前任务完成后单独发送）。压缩会调用当前模型生成摘要，完整记录保留且不新增聊天消息。失败时命令留在草稿，面板与状态栏给出原因，包括“没有可压缩的较早完整轮次”“生成的摘要没有减少上下文用量”“上下文仍超过预算”。

自动压缩时，如果没有可压缩的历史、摘要生成失败或没有减少用量，只要输入仍在预算内，就沿用原上下文继续。摘要生成失败时，上下文面板会显示原因。若输入已经超限且压缩失败，会停止本轮并保留历史。

尝试压缩后，如果占用仍达到 75%，通常要再增长 5 个百分点才会重试。例如在 76% 时失败，下次会等到 81%。达到 95% 时可以提前尝试一次，之后继续冷却。手动压缩、输入超限或模型报告超窗时可以跳过冷却。

## 与桌面版及 pi 的参数对照

对照本机源码版本（2026-10-04），不是在线模型规格承诺。

| 项目 | Tinybot 桌面版 | pi | 鸿蒙版取舍 |
| --- | --- | --- | --- |
| 通用上下文 | 128000，已知 DeepSeek / GLM 5.3 模型 1M | 按模型目录解析 | 通用 200000，补齐六个 1M 型号 |
| 任务轮数 | 默认 200，可配置 | Agent Loop 无固定 200 轮阈值 | 保留 200 |
| 正常输出 token | 可选，未设置则不传 | 按模型 maxTokens 与上下文余量收缩 | Chat Completions / Responses 不传 |
| 自动压缩 | 默认 90% 触发 | 剩余 16384 tokens 触发 | 默认 75% 触发 |
| 压缩保留内容 | 优先用户消息，最多 20000 tokens | 近期约 20000 tokens | 近期约 20000 tokens，按完整用户/助手及工具组切分 |
| 压缩摘要输出 | 默认 1024 tokens | 约预留的 80% | 默认上限 65536 tokens，按模型和窗口余量调整 |
| 流式网络超时 | 初始请求及流空闲 120 秒 | HTTP 空闲默认 300 秒，可选档位 | 120 秒无数据计时，不使用固定总时限 |
| 自动重试 | 最多 3 次，限响应流开始前 | 默认 3 次，基础延迟 2000ms | 最多 2 次（1 秒、2 秒），只重发未提交请求 |

## 常见配置示例

```text
DeepSeek 官方
  协议      chat-completions
  服务地址  https://api.deepseek.com
  模型      deepseek-flash
  密钥      在 platform.deepseek.com 创建

局域网 Ollama
  协议      chat-completions
  服务地址  http://192.168.1.100:11434/v1
  模型      服务器上已安装且支持工具调用的模型
  密钥      打开“无需 API Key”

OpenAI 图片（复用聊天服务）
  服务      OpenAI
  图片协议  openai-images
  图片地址  留空，沿用 https://api.openai.com/v1
  图片模型  gpt-image-1
  密钥      与聊天服务相同
```

| 场景 | 服务地址 | 协议 | 要点 |
| --- | --- | --- | --- |
| 阿里云百炼北京地域 | `https://dashscope.aliyuncs.com/compatible-mode/v1` | chat-completions | 其他地域或 Coding Plan 需换成对应地址与密钥 |
| 智谱通用 API | `https://open.bigmodel.cn/api/paas/v4` | chat-completions | 国际站或 Coding Plan 地址不同 |
| 自建 OpenAI 兼容网关 | 例如 `https://gateway.example.com/v1` | chat-completions | 换基础路径需重填密钥；模型名可与官方同名 |
| OpenAI Responses | `https://api.openai.com/v1` | responses | 与 Chat Completions 共用同一密钥入口 |
| Anthropic Messages | `https://api.anthropic.com/v1` | anthropic-messages | 模型 ID 需手动填写 |
| Google Gemini | `https://generativelanguage.googleapis.com/v1beta` | gemini | 模型 ID 需手动填写；密钥走 `x-goog-api-key` |
| 图片生成（复用聊天密钥） | 留空沿用聊天服务地址 | `openai-images`、`gemini-images`、`seedream-images`、`dashscope-images` | 必须与聊天服务同协议、同主机、同端口 |
| 图片生成（独立服务） | 例如 `https://ark.cn-beijing.volces.com/api/v3` | 同上 | 使用独立地址与密钥，只提供图片模型 |

Ollama 通过其 OpenAI 兼容接口连接服务器，不在手机内运行模型。`127.0.0.1` 指向手机本身，应填写手机能访问的实际服务器地址。使用受保护的代理时可关闭“无需 API Key”并填写密钥。

## 代码入口

| 职责 | 位置 |
| --- | --- |
| 内置预设、协议与密钥入口 | `entry/src/main/ets/model/Provider.ets` |
| 服务配置结构、校验与迁移 | `entry/src/main/ets/model/ProviderProfiles.ets` |
| 图片服务选择与同源校验 | `entry/src/main/ets/model/ProviderProfiles.ets`、`entry/src/main/ets/model/ProviderEndpoint.ets` |
| 图片协议请求编码与响应解析 | `entry/src/main/ets/services/ImageGenerationProtocol.ets` |
| 图片生成与图片检查工具 | `entry/src/main/ets/services/ImageGenerationTools.ets`、`entry/src/main/ets/services/ImageInspectionTools.ets` |
| 图片服务网络请求与下载 | `entry/src/main/ets/services/NativeImageGenerator.ets` |
| 保存服务、密钥写入与清理 | `entry/src/main/ets/services/ProfileSettings.ets` |
| Asset Store 读写 | `entry/src/main/ets/services/CredentialStore.ets` |
| 请求地址、认证头与凭据范围 | `entry/src/main/ets/services/providers/WireProtocols.ets` |
| 协议实例与推理回传开关 | `entry/src/main/ets/services/providers/DefaultProviders.ets` |
| 模型发现 | `entry/src/main/ets/services/ModelDiscovery.ets` |
| 上下文预算、估算与压缩边界 | `entry/src/main/ets/model/ConversationContext.ets` |
| 模型能力与自动路由 | `entry/src/main/ets/model/AssistantOptions.ets` |
| 推理强度档位与请求字段 | `entry/src/main/ets/model/ReasoningEffort.ets`、`entry/src/main/ets/services/providers/ReasoningRequest.ets` |
| 上下文面板 | `entry/src/main/ets/views/ContextDetails.ets` |
| 上下文构成计算 | `entry/src/main/ets/model/ContextBreakdown.ets` |
