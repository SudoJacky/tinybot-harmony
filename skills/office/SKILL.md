---
name: office
description: 用 execute_code 创建或编辑 Word、Excel、PowerPoint，检查幻灯片布局与财报数据。
---

# Office files in Tinybot

Use execute_code with the bundled office library. Read relevant references with read_skill({name:"office",path:"references/pptx.md"}) or the corresponding path below.

- references/docx.md — Word documents and text replacement.
- references/xlsx.md — Excel formulas, tables and cell edits.
- references/pptx.md — slide layouts, charts, images and review.
- references/pptx-editing.md — annotated revisions, object IDs and insertion.
- references/financial-report.md — sourcing and checking financial slides.

Use await workspace.read(path) for private-workspace bytes or await workspace.readText(path) for UTF-8 text.

Use await workspace.write(path, textOrOfficeBytes); it returns a small file receipt. Overwrite text only after readText or read_file;

Office outputs normally require a new private workspace path. For your own existing PPTX draft, read with workspace.read in the same call, edit the bytes, then use workspace.write(path, bytes, {replace:true}); the observed version must still match. Permissions are checked on every call.

Use office.text(bytes) for text extraction. Save Office bytes via workspace.write. For PPTX read the review instructions in references/pptx.md even when editing. Call present_files for delivery. Await each operation before starting the next; committed writes are kept if later code fails.
