# Linux 依赖

优先用 `tinybot-info` 查看当前镜像。`browserReact` 为真时，TSX 页面可以直接引入 `react` 和 `react-dom/client`。`browserVue` 为真时，TSX 页面也可用 `vue`。工作区 HTML 预览禁止动态编译模板，用 Vue 的 `h` 渲染，参考 `references/packing.tsx`。内置运行库只用于浏览器打包，工作区安装的版本优先。Node.js 脚本直接导入这些库时需要安装 npm 包。

## 工作区依赖

用 `linux_packages` 的 `{"action":"list"}` 查看当前工作区直接依赖和镜像源。需要第三方库时，向用户说明包名、用途和版本。用 `{"action":"add","npm":["react@19.3.1","react-dom@19.3.1"],"pip":["humanize==4.12.3"]}` 添加或指定新版本，只填需要的包。用 `{"action":"remove","pip":["humanize"]}` 按包名移除。变更需要工作区导入和导出权限，每次都需用户确认。下载前检查当前联网状态。若用户已关闭联网，请先询问用户，不要自动开启。

- 镜像源由用户在「工作区依赖」上方或「沙盒管理」选择，整台设备的 Linux 工作区共用。默认为阿里云（npm 使用 npmmirror），也可选腾讯云、官方源。切换只更新 npm、pip、uv 和 apk 的默认配置，保留已装依赖和联网开关。遇到缺包或超时，可提醒用户切换后重试。
- 点放大镜搜索 npm 包或按名称查找 PyPI 版本。点包名切换版本，点「依赖树」离线查看实际安装关系。「检查更新」会向用户选择的源查询已安装的直接包名，选中的更新先加入清单。不要把用户的私有清单发往其他服务。
- npm 接受 `express`、`react@19.1.0`、`@scope/pkg@^1.2.3` 等。可导入 `package.json` 中的 `dependencies`。支持确切版本或以 `^`、`~` 开头的完整稳定版本。禁用安装脚本。需要构建原生模块的包可能无法使用。标准镜像里，npm 为空时用 React 快捷项可离线安装 React 和 React DOM 19.3.1，支持 Node.js 服务端渲染。使用自选版本的 React 时一起安装匹配的 `react`、`react-dom`。
- pip 接受包名或确切版本，如 `humanize==4.12.3`。可导入每行一个包的 `requirements.txt`，支持注释。版本选择会筛掉不兼容的 wheel，标准镜像通过 `uv pip` 解析和安装。
- 每组最多 32 项，安装归档合计最多 128 MiB。成功安装后自动记录直接版本。关闭联网后仍可使用。修改一组时保留另一组，取消或安装失败不替换上次成功的版本。npm 和 pip 都会尽量复用已有依赖。仅移除包可离线完成，仍被其他包依赖的库会保留。
- 开启导入时，普通工作区任务、TSX 和 Web 应用会加载当前工作区的 `/work/node_modules` 和 `/work/python`。任务中对这些目录的修改不会保存。交互终端、保存的工具和看板任务不加载它们。

## Alpine 终端

终端有独立的临时可写层。用户可以在终端的「软件包命令」中选择 `apk update && apk search`、`apk add` 或 `apk del --no-network` 再输入包名。断网时使用 `apk search --no-network` 查询已缓存的索引。安装内容仅对当前 Linux 终端生效，重启 Linux 后清除。助手操作终端需要用户逐次确认。

## 手动维护项目级 Python 依赖

优先使用 `tinybot-info` 列出的库和标准库。若项目确实需要新依赖，确认来源、版本、联网许可和项目目录后再运行。以下是示例，版本按实际需求选择。

```sh
set -eu
: "${TINYBOT_PROJECT_DIR:?需要启用项目目录}"
python3 -m pip install --only-binary=:all: --disable-pip-version-check --no-cache-dir \
  --target "$TINYBOT_PROJECT_DIR/packages" 'humanize==4.12.3'
PYTHONPATH="$TINYBOT_PROJECT_DIR/packages" python3 -c 'import humanize; print(humanize.__version__)'
```

每次使用时显式设置 `PYTHONPATH`。项目目录只在成功退出后保存。精简镜像没有 pip 或 Node.js。离线可将可信的纯 Python 模块作为输入文件导入，在代码中使用 `sys.path.insert(0, "/work/inputs")`。Web 应用、TSX 和看板工具不自动加载项目目录或挂载目录。
