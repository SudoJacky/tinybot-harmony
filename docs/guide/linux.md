# Linux 沙盒

在 Tinybot 里可以运行 Python、Shell 和 SQLite，把脚本保存成工具，或者在手机上启动一个网页，让同一 Wi-Fi 下的电脑访问。

在对话右上角打开「浏览器与 Linux」。平板和电脑也可以从会话详情打开。

- 「Linux 脚本」可直接写代码，不会因为打开编辑器就启动虚拟机。试试「查询 SQLite」，点「运行」后在「任务」里查看结果 `42`。切回「脚本」可以继续修改。
- 「Linux 终端」会连接交互式 Shell。可以搜索和复制屏幕内容，也可以把选区带回对话。
- 点右上角的齿轮，或在「设置 → 工具与权限 → 沙盒管理」查看运行状态和读写权限。首次启动要准备镜像，可用「手动预热」提前准备。「运行自检」会在独立目录里检查 Python 和 SQLite。若显示「当前安装包未包含 Linux 运行时」，需要安装带 Linux 引擎和镜像的版本。

## 先跑一个网页

1. 打开「Linux 脚本」，点齿轮，开启「允许沙盒联网」。联网权限同时适用于终端和脚本，默认关闭。如果提示重启后生效，请先保存代码，完全退出 Tinybot，再打开「Linux 脚本」。
2. 回到空白编辑器，点「温度换算」，会插入一个用 Python 标准库编写的网页示例。
3. 点右下角的「Web」，保留访问端口 `8080` 和 Linux 端口 `8000`，点「仅本机启动」。
4. 任务页显示地址后，点地址可在系统浏览器中打开，点旁边的按钮可复制。点网页上的 `100 °C`，结果应为 `212.0 °F`。也可以在「沙盒管理」打开网页、复制地址或停止任务。

### 在另一台设备打开

先停止本机服务，在启动页选「局域网」，点「局域网启动」。确认本次分享后，复制页面显示的完整地址，例如 `http://192.168.1.20:8080/`。在另一台设备上打开这个地址。每台设备的 `127.0.0.1` 都指向自己。

- Tinybot 使用当前 Wi-Fi 或以太网的私有 IPv4 地址。访客网络、设备隔离和防火墙可能阻止访问。检测到默认网络或地址变化时，服务会停止。
- 这是临时的 HTTP 服务。能连到该地址的设备都可能发起请求。请只在可信网络上使用，避免分享私密数据或开启开发调试器。Tinybot 不提供公网地址、登录验证或 HTTPS。
- 系统可能暂停后台应用。完全退出 Tinybot 后服务结束，重启后需要手动再次启动。运行期间独占 Linux 任务通道，其他脚本和看板任务需要等服务停止，交互终端仍可使用。

### 换成自己的应用

在工作区打开 `.py` 或 `.sh` 文件，点工具栏的「Linux」，或从文件菜单选择「在 Linux 中编辑」。服务需要在前台运行，在沙盒里监听 `0.0.0.0`，并从环境变量 `PORT` 读取 Linux 端口。访问端口和 Linux 端口都可选 1024 到 65535 之间的整数。

标准镜像带有 Flask。下面的程序提供一个返回 JSON 的接口。把代码放入脚本编辑器，用「启动 Web 应用」运行，再打开显示地址下的 `/api/status`。

```python
import os
from flask import Flask

app = Flask(__name__)

@app.get("/api/status")
def status():
    return {"ok": True, "app": "Tinybot"}

app.run(host="0.0.0.0", port=int(os.environ["PORT"]), debug=False, use_reloader=False)
```

多文件应用可以在「文件和参数」里列出输入文件，例如 `site/index.html` 和 `site/style.css`。批量输入保留相对路径。若只想预览这个静态网站，可以用 Shell 脚本启动下面的命令。

```sh
python3 -m http.server "$PORT" --bind 0.0.0.0 --directory /work/inputs/site
```

只提供专门的网站目录。Web 应用只接收选定的输入文件，不能导出文件，也不会加载挂载目录或持久项目目录。修改代码和资源后需要停止并重新启动。

## 处理工作区文件

在「文件和参数」中从工作区选择输入文件，也可以在文件预览菜单中选择「加入 Linux 输入文件」。运行成功后，在任务结果里点输出文件即可预览。例如，空白编辑器的「生成 CSV」会把结果写入 `report.csv`。如果工作区已经有同名文件，请同时修改示例代码里的文件名和输出路径。

「终端」保留交互状态。「脚本」的普通运行和助手默认的 `run_linux` 调用在各自的 `/work` 目录中执行，命令和变量不会延续。连续运行 Python 脚本时，沙盒会复用已加载的解释器和常用标准库。每次仍会创建新进程，上一轮修改的模块、变量和临时文件不会带到下一轮。工作区脚本可以携带文件，助手操作交互终端则需要逐条确认。

| 操作 | 脚本里的位置 |
| --- | --- |
| 编辑器输入文件，或 `inputPaths` | `/work/inputs/原相对路径` |
| 编辑器输出文件，或 `outputPaths` | `/work/outputs/原相对路径` |
| 助手调用的 `inputPath` 和 `outputPath` | `/work/input` 和 `/work/output` |
| 允许的只读挂载快照 | `$TINYBOT_MOUNTS_DIR` |
| 已启用的项目目录 | `$TINYBOT_PROJECT_DIR` |

每个方向最多 24 个文件、合计 128 MiB，还会受到可用存储空间限制。导出只创建新文件，成功退出后才会发布。脚本旁的模块和资源要逐个指定。若从单文件调用的回执进入编辑器，按界面显示的路径读取和写入。

可以让助手直接运行私有工作区的 `reports/summary.py`，传入 `{"month":"2026-04"}`。工具会根据扩展名选择 Python 或 Shell。参数是环境变量 `TINYBOT_ARGS` 中的 JSON 对象，最大 16 KiB。Skill 可以提供 `scripts/` 下的脚本，直接调用时会展示源码、参数和路径，请逐次检查。安装和阅读 Skill 不会执行脚本。

## 依赖与环境

在终端或普通 Shell 脚本里执行 `tinybot-info`，可查看 Python 版本、SQLite、可用命令和常用库。某个包显示 `null` 时表示没有安装。标准镜像提供 Flask、requests、Beautiful Soup、feedparser、openpyxl、Pillow、pypdf、PyYAML 和 pip。精简镜像可用 Python 标准库和 SQLite。

如果项目需要额外依赖，在项目中启用持久目录、工作区导入和导出以及联网，再运行普通 Shell 脚本。以下示例将固定版本的依赖放进项目目录。只安装来自可信来源的包。

```sh
set -eu
: "${TINYBOT_PROJECT_DIR:?请先启用项目目录}"
python3 -m pip install --only-binary=:all: --no-cache-dir --disable-pip-version-check \
  --target "$TINYBOT_PROJECT_DIR/packages" 'humanize==4.12.3'
PYTHONPATH="$TINYBOT_PROJECT_DIR/packages" python3 -c 'import humanize; print(humanize.__version__)'
```

项目目录在普通任务成功后保存。失败或取消会丢弃该次修改。同一沙盒中反复读取未改动的项目时，可以复用上次导入的快照。挂载的外部文件夹仍会在每次运行时重新读取。后续脚本需要显式设置 `PYTHONPATH`。系统根目录只读。离线时也可以把可信的纯 Python 模块作为文件导入。

## 把脚本保存为工具

可以先在空白的 Python 编辑器选择「计算合计」，再点「更多 → 保存为工具」。确认工具名称、默认参数和代码后保存。点「运行」会得到 `{"total": 60}`，打开 `discount` 再运行会得到 `{"total": 54.0}`。「恢复默认」会撤销本次的参数修改。返回「我的工具」可以再次打开、复制 ID 或删除工具。

也可以在「脚本」里填入下面的代码，打开「文件和参数」，输入 `{"count":3}`，移除文件映射。选择「更多 → 保存为工具」，检查源码，填写名称。保存后从「我的工具」打开，把 `count` 改为 5 并运行，结果应为 `{"total": 10}`。

```python
import json, os
args = json.loads(os.environ["TINYBOT_ARGS"])
print(json.dumps({"total": args["count"] * 2}))
```

- 每个工作区最多 16 个工具。默认参数最多 16 项、4096 个字符，名称以英文字母开头，值可以是文本、数字或布尔值。调用时只能覆盖已声明的同类型参数。
- 保存的是本机副本。修改原脚本不会改变已保存的工具。工具和授权不随常规备份迁移。删除后原 ID 失效，即使重新使用同一名称，也要重新绑定。
- 工具在独立任务中运行，遵循沙盒联网开关，不能自动使用工作区文件、挂载目录或项目目录。不要把密钥写进源码或参数。
- 在「我的工具」复制工具 ID，发给助手后可要求调用。助手的每次调用都需要确认。

### 接到看板并定时更新

保存时明确开启「允许本工作区的看板调用」。这会允许该工作区的看板在前台用声明的参数运行此工具，无需逐次确认。工具要向标准输出写入一个完整 JSON 对象。日志写到标准错误，输出被截断时看板会拒绝结果。

可以把复制的 ID 发给助手，请它在同一工作区创建[生活看板](/guide/life-boards)卡片，用 `{"type":"linux","action":"复制的工具 ID"}` 作为数据源，声明数字输入 `count`，显示 `/data/total`。HTML 卡片可通过 `tinybot.panel.refresh({count:5})` 传参。

需要周期刷新时设置 `refreshMinutes`，范围 1 到 1440 分钟。只有 Tinybot 在前台时才检查到期任务。可以暂停、手动刷新或查看运行记录。失败时保留上次数据。桌面小组件不会自行启动 Linux。

### 从工作区 HTML 预览传参

在当前工作区创建 HTML 文件，把下面的 ID 换成复制的真实值。打开文件预览，点击按钮并确认此次运行后，页面可以读取结果。

```html
<button id="run">计算</button>
<output id="answer"></output>
<script>
document.querySelector('#run').onclick = async () => {
  const out = document.querySelector('#answer')
  try {
    const data = await tinybot.linux.run('lx-replace-with-user-id', { count: 21 })
    out.textContent = data.total
  } catch (error) {
    out.textContent = error.message
  }
}
</script>
```

该接口只在支持 Linux 的工作区 HTML 预览中开放，要求用户点击和原生确认。页面隐藏或关闭会取消本次请求。普通外部浏览器没有这个接口，需要通过 Web 应用自身的 HTTP 接口交互。

## 排查启动与访问问题

| 现象 | 检查方式 |
| --- | --- |
| 提示上次启动中断 | 在「沙盒管理」里检查联网和内存设置，再手动预热。成功后恢复自动预热。 |
| 提示启动超时 | 确认服务在超时前监听 `0.0.0.0:$PORT`，进程没有提前退出。查看执行记录里的报错。 |
| 端口映射失败 | 换一个未占用的访问端口，确认网络地址仍然有效。 |
| 另一台设备连不上 | 用「局域网启动」后显示的地址，检查网络隔离，保持 Tinybot 在前台。 |
| 无法确认端口已关闭 | 完全退出 Tinybot 并重开。若再次发生，保留运行日志以便排查。 |
