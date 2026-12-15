# PowerPoint revisions

Use office.editPptx(bytes,[{slide:1,find:"old",replace:"new"}]) for text unique within a paragraph.

For PPT annotations, read the recorded file version once per path with await workspace.read(path,version). Check office.inspectPptx(bytes,slide).slideId against the annotation when present. On a stale version or mismatch ask for the target again.

Use office.editPptx(bytes,[{slide,objectId,changes:{x,y,fill}}]) when objectId is present, or element:elementId for older annotations.

Set a slide background with {slide,background:"#EAF0FC"}, {slide,background:{type:"gradient",start:"#EAF0FC",end:"#8CABDA",angle:45}},

{slide,background:{type:"image",data:imageBytes}} or {slide,background:null} to restore the inherited background.

Apply all approved edits and insertions for the same file in one batch against those bytes. Every slide number refers to the original slide order. Preserve unrelated content and slide comments.

Use {slide,insertSlide:{elements:[...]}} to add a page AFTER that original page, or {slide,insert:[...]} to add editable elements to it.

Multiply normalized bounds x,w by inspectPptx.width and y,h by inspectPptx.height (inches). Honor insert.type, preset, asset and comment.

Use type:"table", rows:[["Name","Cost"],["Plan A",12]] for native editable tables. Ask for missing data instead of inventing it.

Changes may update geometry, text formatting, shape preset, image data, table rows, chart data, title, legend and colors. Pass {theme} as the third argument for theme changes.

Use changes:{duplicate:{id:"newName",x,y}} to make an editable copy on the same slide. Use changes:{remove:true} only for an object the user asked to delete.
