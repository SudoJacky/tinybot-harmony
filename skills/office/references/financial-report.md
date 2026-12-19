# Financial slides

For financial PPT reports, start with primary filings and releases (prefer their HTML filing/exhibit when a PDF read fails). Build a single data table with const f=office.financials({source:"https://…",series:[{id:"fcf",label:"Free cash flow",unit:"USD billion",points:[{period:"2024",value:3.581},{period:"2025",value:6.22}]}]}); each series or point may override source.

Use f.value(id,period) for figures, f.yoy(id,period) for percentage growth, and {...f.chart([id],["2024","2025"]),chart:"bar"} for editable chart data. Compare audited actuals separately from management outlook and analyst inference. Put the source and units on slides.

Before creating the deck, use f.verify([{id:"fcf",period:"2025",kind:"yoy",expected:74,decimals:0}]) for headline numbers and historical claims. Kinds: value, yoy, record, first_decline; record/first_decline require boolean expected and consecutive history. Correct failed claims, then verify again. Return a compact record of financial checks and slide review with delivery.
