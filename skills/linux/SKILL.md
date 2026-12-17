---
name: linux
description: 在 Tinybot 的 Linux 沙盒中运行或排查 Python、Shell、SQLite、Node.js 脚本，处理工作区文件，管理 npm 和 pip 依赖，开发 React、Vue、TSX 网页与本地 Web 服务。
---

# Linux 沙盒

先检查当前对话是否提供 `run_linux`。若没有，说明当前构建或权限不支持运行。可以继续准备源文件。不要声称已执行。

- 需要了解环境时用 `{"language":"shell","source":"tinybot-info"}`。查看返回的 Python 和依赖版本。联网状态以当前工具说明为准。
- 一次性计算用 `language` 和 `source`。已有脚本用 `{"script":"reports/sales.py","args":{"month":"2026-04"}}`。参数通过 `json.loads(os.environ["TINYBOT_ARGS"])` 读取，不要拼进命令。
- 每个项目使用独立的私有子目录，优先只传 `script`。默认递归导入入口所在目录的副本，Python、Shell、Node.js 从该目录运行，TSX 的相对导入从入口解析。每次启动刷新，入口外的输入文件不限数量，内容合计最多 128 MiB。隐藏项、符号链接、node_modules、venv、__pycache__ 和常见密钥扩展名被排除。不要把敏感数据放在项目中。根目录脚本、内联代码和 Skill 没有自动导入。单文件 `inputPath`、`outputPath` 对应 `/work/input`、`/work/output`。批量 `inputPaths`、`outputPaths` 保留相对路径，位于 `/work/inputs/`、`/work/outputs/`。显式指定输入时默认只导入所列文件，保持 `/work` 工作目录。需要项目外的额外文件时搭配 `projectFiles:true` 和 `inputPaths`，只运行入口可设 `projectFiles:false`。每次最多导出 24 个文件，只能写新文件。
- 例如分析 CSV 的空值分布，用 `{"skill":"linux","script":"scripts/csv_summary.py","inputPath":"data.csv"}`。执行 Skill 脚本需要用户逐次确认。安装或阅读 Skill 不会执行代码。
- 默认任务是一次性低权限进程。只有用户明确要求操作当前终端时，才用 `session:"terminal"` 和内联命令。终端与工作区文件相互独立。
- 工作区任务的系统目录只读。工作区依赖和终端 apk 的区别见 `references/packages.md`。不要默认下载或升级依赖。
- Node.js 使用 `language: "javascript"` 或 `.js`、`.mjs`、`.cjs` 文件。浏览器页面使用 `language: "tsx"` 或 `.tsx`、`.jsx`、`.ts` 文件。标准镜像可以直接用 React 和 Vue 3。将页面挂载到 `#root`。参考 `references/palette.tsx`、`references/split.tsx` 和 `references/packing.tsx`。例如 `{"script":"src/app.tsx","outputPath":"demo.html"}` 会打包单个 HTML。省略 `outputPath` 只能检查构建结果，工具调用不会打开交互预览。用户可在脚本编辑器点「预览」，在「任务 → 网页」里试用和导出 HTML。
- 导出到工作区预览的 HTML 需自包含。避免表单提交和动态编译模板。用按钮事件更新页面，Vue 使用渲染函数 `h`。
- 准备 Web 应用时，把程序和所需资源写进私有工作区。参考 `references/server.js`、`references/server.py` 或 `references/poll/`。从 `PORT` 读取端口，监听 `0.0.0.0`。Node.js 读取相邻文件时用 `new URL('./public/index.html', import.meta.url)`。优先用 `script` 直接指定已有入口，用户可以从运行记录继续编辑和重启。静态站点可将 `exec tinybot-web .` 保存到 `site/start.sh`，与 `site/index.html` 和所需资源放在同一目录。先用 `linux_packages` 检查或申请变更依赖，见 `references/packages.md`。
- 用户要求启动服务时，用 `run_linux` 的 `{"web":"local","script":"web-poll/server.mjs"}`。TSX 入口会自动打包并提供静态服务。也可用内联代码。默认本机端口 `hostPort` 为 8080，沙盒端口 `guestPort` 为 8000。本机无需联网。仅当用户明确要求分享给局域网时才用 `"web":"lan"`，需要沙盒允许联网，且每次都需用户确认。避免暴露私密文件、调试器、令牌或任意命令接口。
- 收到 `running` 后提供返回的实际地址。用 `{"web":"status"}` 查询本会话启动的服务和近期日志，用 `{"web":"stop"}` 停止。服务独占任务通道，修改依赖或重新部署前先停止。不要把临时地址描述为公网部署或承诺应用退出后继续运行。
- 根据退出码、错误和实际生成文件报告结果。输出被截断时，用摘要或导出文件保留需要的数据。
- 用户保存的工具可以用 `{"action":"用户提供的工具 ID","args":{"count":5}}` 运行，需要确认。要从工作区 HTML 预览调用工具，或给看板接入 Linux 数据、定时刷新，读取 `references/panels.md`。
