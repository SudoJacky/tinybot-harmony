---
name: linux
description: 在 Tinybot 的 Linux 沙盒中运行或排查 Python、Shell、SQLite、Node.js 脚本，处理工作区文件，管理 npm 和 pip 依赖，开发 React、Vue、TSX 网页与本地 Web 服务。
---

# Linux 沙盒

先检查当前对话是否提供 `run_linux`。若没有，说明当前构建或权限不支持运行。可以继续准备源文件。不要声称已执行。

- 需要了解环境时用 `{"language":"shell","source":"tinybot-info"}`。查看返回的 Python 和依赖版本。联网状态以当前工具说明为准。
- 一次性计算用 `language` 和 `source`。已有脚本用 `{"script":"reports/sales.py","args":{"month":"2026-04"}}`。参数通过 `json.loads(os.environ["TINYBOT_ARGS"])` 读取，不要拼进命令。
- 私有工作区文件必须逐个声明。单文件 `inputPath`、`outputPath` 对应 `/work/input`、`/work/output`。批量 `inputPaths`、`outputPaths` 保留相对路径，位于 `/work/inputs/`、`/work/outputs/`。脚本旁的组件、样式和资源也要列入 `inputPaths`，不要重复添加入口文件。输出只能写新文件。
- 例如分析 CSV 的空值分布，用 `{"skill":"linux","script":"scripts/csv_summary.py","inputPath":"data.csv"}`。执行 Skill 脚本需要用户逐次确认。安装或阅读 Skill 不会执行代码。
- 默认任务是一次性低权限进程。只有用户明确要求操作当前终端时，才用 `session:"terminal"` 和内联命令。终端与工作区文件相互独立。
- 工作区任务的系统目录只读。工作区依赖和终端 apk 的区别见 `references/packages.md`。不要默认下载或升级依赖。
- Node.js 使用 `language: "javascript"` 或 `.js`、`.mjs`、`.cjs` 文件。浏览器页面使用 `language: "tsx"` 或 `.tsx`、`.jsx`、`.ts` 文件。标准镜像可以直接用 React 和 Vue 3。将页面挂载到 `#root`。参考 `references/palette.tsx`、`references/split.tsx` 和 `references/packing.tsx`。例如 `{"script":"src/app.tsx","inputPaths":["src/theme.css"],"outputPath":"demo.html"}` 会打包单个 HTML。省略 `outputPath` 只能检查构建结果，工具调用不会打开交互预览。用户可在脚本编辑器点「预览」，在「任务 → 网页」里试用和导出 HTML。
- 开发 Web 应用时，把程序和所需资源写进私有工作区。参考 `references/server.js`、`references/server.py` 或 `references/poll/` 下的三文件项目。从 `PORT` 读取端口，监听 `0.0.0.0`。静态站点可用 Shell 运行 `exec tinybot-web inputs/site`，输入中必须包含 `site/index.html` 和所需资源。让用户在脚本编辑器选择「更多 → 启动 Web 应用」，宽屏时点「Web 应用」。若已有「本机启动」按钮，可直接启动，用「更多 → 端口与局域网」调整设置。仅本机启动无需开启沙盒联网，局域网分享需要用户联网并确认。普通工具调用会超时，不能代替用户发布服务。避免暴露私密文件、调试器、令牌或任意命令接口。
- 根据退出码、错误和实际生成文件报告结果。输出被截断时，用摘要或导出文件保留需要的数据。
- 用户保存的工具可以用 `{"action":"用户提供的工具 ID","args":{"count":5}}` 运行，需要确认。要从工作区 HTML 预览调用工具，或给看板接入 Linux 数据、定时刷新，读取 `references/panels.md`。
