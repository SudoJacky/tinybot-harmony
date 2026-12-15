# PowerPoint

For PPTX, start with office.pptx({theme:{name,fontFace,background,text,muted,accent,accent2},slides:[{layout:"cover"|"chart"|"summary",title,subtitle,source,points:["Short takeaway"],metrics:[{value:"12%",label:"Growth"}],charts:[{chart:"bar",categories:["2024","2025"],series:[{name:"Revenue",values:[10,12]}]}]}]}).

Cover takes metrics, summary takes up to four points and metrics, chart takes one chart and up to three brief points or two charts and one point. Omit unused fields. Use one takeaway per slide and keep detailed evidence in the appendix.

Before delivering a PPTX, call await workspace.reviewPptx(bytes). It renders every page using Tinybot preview and reports overlap, overflow, off-slide objects and small body text by page and element. Fix issues and rerun review on the revised bytes before saving. Return only compact results (e.g. review.pages.filter(p=>p.issueCount)).

After saving the draft and before present_files, use view_image({path,slide}) when available to see screenshots of the user-requested pages and key created or revised pages. Use 1-based slide numbers. Check readability and visual layout, then fix any problems and recheck the revised pages. Only report screenshot review if the image was received.

## Custom layouts

For custom layouts use slides:[{background,elements}] instead.

Each element needs a unique id per slide and x,y,w,h in inches on a 13⅓ × 7.5 slide. Array order is back to front. Optional rotate is in degrees.

Types: text (text,fontSize in points,fontFace,color,bold,italic,align,verticalAlign); image (data: await workspace.readSlideImage(path),alt).

Read generated-images/... or other workspace images with workspace.readSlideImage to get PowerPoint-compatible PNG/JPEG bytes. Pass the bytes as image data to embed them in the presentation.

shape (shape: rect,roundRect,ellipse,triangle,diamond,hexagon,chevron,rightArrow,star5,line). Text and shapes accept fill,stroke,strokeWidth in points.

type:"chart" adds an editable chart with an embedded workbook. Use chart:"bar"|"line"|"doughnut", categories:["Q1","Q2"], series:[{name:"Revenue",values:[12,18]}], optional title, legend and colors. Doughnut uses one nonnegative series.

Colors accept six-digit hex or the theme keys background,text,muted,accent,accent2; use none for transparent fill or stroke.
