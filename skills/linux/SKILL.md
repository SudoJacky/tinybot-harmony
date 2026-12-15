---
name: linux
description: 在 Tinybot 的 Linux 沙盒中运行或排查 Python、Shell、SQLite 脚本，处理工作区文件，管理项目依赖，编写可运行的 Web 应用。
---

# Linux 沙盒

先检查当前对话是否提供 `run_linux`。若没有，说明当前构建或权限不支持运行。可以继续准备源文件。不要声称已执行。

- 需要了解环境时用 `{"language":"shell","source":"tinybot-info"}`。查看返回的 Python 和依赖版本。联网状态以当前工具说明为准。
- 一次性计算用 `language` 和 `source`。已有脚本用 `{"script":"reports/sales.py","args":{"month":"2026-04"}}`。参数通过 `json.loads(os.environ["TINYBOT_ARGS"])` 读取，不要拼进命令。
- 私有工作区文件必须逐个声明。单文件 `inputPath`、`outputPath` 对应 `/work/input`、`/work/output`。批量 `inputPaths`、`outputPaths` 保留相对路径，位于 `/work/inputs/`、`/work/outputs/`。脚本旁的模块也需要显式导入并设置搜索路径。输出只能写新文件。
- 例如分析 CSV 的空值分布，用 `{"skill":"linux","script":"scripts/csv_summary.py","inputPath":"data.csv"}`。执行 Skill 脚本需要用户逐次确认。安装或阅读 Skill 不会执行代码。
- 默认任务是一次性低权限进程。只有用户明确要求操作当前终端时，才用 `session:"terminal"` 和内联命令。终端与工作区文件相互独立。
- 根文件系统只读。项目依赖见 `references/packages.md`。不要默认下载或升级依赖。
- 开发 Web 应用时，把程序和所需资源写进私有工作区。参考 `references/server.py`，通过 `PORT` 读取端口，监听 `0.0.0.0`。让用户在脚本编辑器选择“启动 Web 应用”。普通工具调用会超时，不能代替用户发布服务。避免暴露私密文件、调试器、令牌或任意命令接口。
- 根据退出码、错误和实际生成文件报告结果。输出被截断时，用摘要或导出文件保留需要的数据。
- 用户保存的工具可以用 `{"action":"用户提供的工具 ID","args":{"count":5}}` 运行，需要确认。要从工作区 HTML 预览调用工具，或给看板接入 Linux 数据、定时刷新，读取 `references/panels.md`。
