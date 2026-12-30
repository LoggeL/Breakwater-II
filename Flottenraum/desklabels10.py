from pathlib import Path
import json
s=Path(__file__).parent
doc=json.loads((s/'dailies/show.json').read_text('utf-8'))
header=['#pragma once','struct Item10{const wchar_t *title;int first,last;};']
for k,label in [('labels','cameras10'),('chapters','shots10'),('cuts','directed10')]:
    rows=doc[k]
    header.append('constexpr Item10 '+label+'[]={')
    for row in rows:
        header.append('    {L%s,%s,%s},'%(json.dumps(row.get('label',row['name']),ensure_ascii=True),row['first'],row['last']))
    header.append('};')
(s/'desklabels10.h').write_text('\n'.join(header)+'\n','ascii')

