# Word

Use office.docx([{heading:"Title",level:1},{text:"Paragraph"},{table:[["Item","Value"]]}]) for new documents. For edits use office.editDocx(bytes,[{find:"old",replace:"new"}]). Match unique text within one paragraph.

Example: const bytes = await workspace.read(input.source); return await workspace.write(input.output, office.editDocx(bytes,input.edits));
