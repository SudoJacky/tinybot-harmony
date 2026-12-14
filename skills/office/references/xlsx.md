# Excel

Create with office.xlsx([{name:"Sheet1",rows:[["Item",12],[null,{formula:"B1+1"}]]}]). Edit with office.editXlsx(bytes,[{sheet:"Sheet1",cell:"B2",value:15}]).

Example: const bytes = await workspace.read(input.source); return await workspace.write(input.output, office.editXlsx(bytes,input.edits));
