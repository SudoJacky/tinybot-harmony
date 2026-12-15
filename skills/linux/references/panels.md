# Linux 工具与看板

将下面的脚本放进 Linux 脚本编辑器，设置参数 `{"count":3}`。保存为工具时检查脚本，按需允许本工作区看板调用，并复制工具 ID。

```python
import json, os
args = json.loads(os.environ["TINYBOT_ARGS"])
print(json.dumps({"total": args["count"] * 2}))
```

让用户提供真实的工具 ID。看板的 `source` 只接受类型和 ID，参数来自看板声明的 `inputs`。工具接收原有默认值和本次参数，必须在 stdout 写一个完整的 JSON 对象，诊断信息写 stderr。

```json
{
  "version": 1, "title": "翻倍", "size": "S",
  "data": {"total": 6},
  "inputs": {"count": {"type": "number", "default": 3}},
  "source": {"type": "linux", "action": "lx-replace-with-user-id"},
  "nodes": [{"id": "result", "kind": "Metric", "value": {"path": "/data/total"}}]
}
```

HTML 看板可通过 `tinybot.panel.refresh({count:5})` 传参，在 `tinybot.panel.onUpdate` 中读取结果。只有用户需要定时更新时才设置 `refreshMinutes`（1–1440 分钟）。刷新仅在 Tinybot 前台运行，支持暂停、手动刷新和取消。发布时只校验工具授权和参数，首次刷新才执行工具。不要将密码放进默认参数、输出或页面。

## 工作区 HTML 文件

在 Tinybot 的工作区 HTML 预览中，通过按钮点击事件调用 `await tinybot.linux.run('lx-replace-with-user-id', {count: 5})`。先检查 `window.tinybot?.linux?.available`，使用真实 ID，处理用户拒绝和工具失败。返回值是工具输出的 JSON 对象，显示文本用 `textContent`。只可调用当前工作区已保存的工具，每次需要原生确认。不要在加载或定时器里调用。普通浏览器不提供这个接口，跨设备访问请使用独立 Web 应用。
