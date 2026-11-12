import sys; sys.path.insert(0,'tools/md')
from pathlib import Path
from compare import Ram, symbols
from mdrun import Runner
rom=Path('md/out/rom.bin'); syms=symbols(rom); r=Runner(rom); ram=Ram(r); ram.swap=True
ent=[int(a[11:]) for a in sys.argv[1:] if a.startswith('--entrance=')]
pokes=[a.split(',') for a in sys.argv[1:] if not a.startswith('--')]
for i in range(300):
    ram.put_word(syms['test_magic'],0x7E57); ram.put(syms['test_joy'],0xFF)
    for k,v in pokes: ram.put(syms[k],int(v))
    if ent: ram.put(syms['test_entrance'], ent[0]+1)
    if i==150: ram.put_word(syms['test_prof_on'],1); f0=ram.word(syms['test_frame'])
    r.run('')
n=ram.word(syms['test_frame'])-f0
names=['player','level','status','test/rec','display','sound+dma','vblank wait','loop top','arcs','displays','fx','dirty','sprites','actors draw','actors tick','-']
print(sys.argv[1:], 'frames',n, {names[k]: round((ram.word(syms['test_prof']+4*k)<<16|ram.word(syms['test_prof']+4*k+2))/n,1) for k in range(16) if names[k] != "-"})
