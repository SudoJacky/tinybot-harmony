# 项目级 Python 依赖

优先使用 `tinybot-info` 列出的库和标准库。若项目确实需要新依赖，确认来源、版本、联网许可和项目目录后再运行。以下是示例，版本按实际需求选择。

```sh
set -eu
: "${TINYBOT_PROJECT_DIR:?需要启用项目目录}"
python3 -m pip install --only-binary=:all: --disable-pip-version-check --no-cache-dir \
  --target "$TINYBOT_PROJECT_DIR/packages" 'humanize==4.12.3'
PYTHONPATH="$TINYBOT_PROJECT_DIR/packages" python3 -c 'import humanize; print(humanize.__version__)'
```

每次使用时显式设置 `PYTHONPATH`。项目目录只在成功退出后保存。精简镜像没有 pip。离线可将可信的纯 Python 模块作为输入文件导入，在代码中使用 `sys.path.insert(0, "/work/inputs")`。Web 应用和看板工具不自动加载项目依赖或挂载目录。
