import re,sys,csv,statistics as st
PUB={"128f":(358494,9127150,691186),"128s":(22709640,190085952,268445)}
OURS={"128f":(206475,6759829,645788)}
rows=[]
for d in sys.argv[2:]:
    s=open(sys.argv[1]+"/"+d+".log",encoding="latin1").read().replace("\0","")
    ps=d[:4]; body=s[s.index("Testbench"):]
    ticks=[tuple(map(int,t)) for t in re.findall(r"\[TICK\] (\d+) (\d+) (\d+)",body)]
    clk=re.findall(r"\[CLK\]\t\S+ (\d+) slh_(\w+)",body)
    acc={}
    for i,(c,op) in enumerate(clk):
        a,b=ticks[2*i],ticks[2*i+1]
        assert b[0]-a[0]==int(c),(d,i)
        acc.setdefault(op,[]).append((int(c),b[1]-a[1],b[2]-a[2]))
    print(d,"PASS",s.count("[PASS]"),"FAIL",s.count("[FAIL]"),"end",s.strip().splitlines()[-1])
    for k,op in enumerate(("keygen","sign","verify")):
        v=acc.get(op,[]);
        if not v: continue
        c,i,p=(st.mean(x[j] for x in v) for j in range(3)); w=i-2*p
        rows.append([ps,d[5:],op,len(v),round(c),min(x[0] for x in v),max(x[0] for x in v),PUB[ps][k],"%.4f"%(c/PUB[ps][k]),round(i),round(2*p),round(w)])
        print("  %-7s n=%-3d mean %12.0f  range %d-%d  published %d  %+.2f%%  insns %.0f  polling %.0f  other %.0f"%(op,len(v),c,rows[-1][5],rows[-1][6],PUB[ps][k],100*(c/PUB[ps][k]-1),i,2*p,w))
csv.writer(open(sys.argv[1]+"/sloth_rerun.csv","w",newline="\n"),lineterminator="\n").writerows([["param_set","test","op","runs","cycles_mean","cycles_min","cycles_max","cycles_published","ratio_to_published","instructions_mean","polling_instructions_mean","other_instructions_mean"]]+rows)
