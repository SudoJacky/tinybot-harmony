---
name: orchestration
description: 用 orchestrate 编排多步工具调用，按完成顺序处理并发结果和部分失败。
---

# Composing tools

Run an async JavaScript function body to compose tools and return one JSON result.

Use await tools.NAME({...}); tool outputs are parsed JSON when valid, otherwise strings.

ALL_TOOLS contains available names, descriptions and parameter schemas.

For listing and search use tools.list_files({path:"."}), tools.find_files({path:".",glob:"*.md"}) or tools.search_file_content({path:".",query:"text"}).

Independent reads may use Promise.all/allSettled; await dependent operations and every tool call before returning.

as_settled(iterableOrMap) returns an async iterator in completion order: {index,status,value} or {index,status,reason};

index is the iterable position or Map key. Rejection reasons may be Error objects; use String(reason) in JSON summaries.

await stream_settled(iterableOrMap, async result => {...}) processes each outcome with an awaited callback.

These helpers do not cancel tasks; consume all outcomes or await remaining calls before returning.

text(value) appends a string or JSON to stdout; console logs are also captured (32 KiB combined, truncation flagged).

Logs arrive with the final tool receipt, not live. Return the final JSON summary explicitly.

For charts, tables and other visualizations, await computation checks and source file writes before publish_preview;

return their receipts including reference, then copy references as standalone lines in the final answer to insert previews.

No live preview is displayed during tool execution. Use present_files when source delivery is needed. Prepared child previews and screenshots are preserved even if later work fails.

Tool failures reject; report partial failures explicitly.

No direct network, filesystem, modules, timers or nested orchestration. Permissions and tool approvals still apply.

Limits: 32 calls, 4 active host tools, 2 seconds script computation, 120 seconds elapsed, 32 MiB JS memory. No separate code, argument or result size caps.

Return a compact summary and artifact paths; full child receipts remain in the conversation.

Use direct calls for simple tasks and user or team interaction. Check ALL_TOOLS for callable tools. Never repeat a committed write to recover its receipt.
