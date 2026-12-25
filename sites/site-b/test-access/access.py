# Site B access test: who, address, port, expected
import subprocess,concurrent.futures as f
T=[]
E,P,D="10.1.60.10 443","10.1.60.20 8443","10.1.60.53 53"
for w in ("student","faculty","staff","itadmin"): T+=[(w,E,1,"Envoy"),(w,P,1,"posture"),(w,D,1,"DNS"),(w,"10.1.70.10 8001",0,"app directly")]
T+=[("itadmin","10.1.10.2 22",1,"Site A switch SSH"),("itadmin","10.2.10.10 22",1,"Site B switch SSH"),("student","10.1.10.2 22",0,"Site A switch SSH"),("student","10.2.10.10 22",0,"Site B switch SSH"),("student","10.1.60.10 22",0,"Envoy SSH"),
("switch","10.1.60.30 49",1,"TACACS+"),("student","10.1.60.30 49",0,"TACACS+"),
("guest","10.2.80.10 443",1,"portal"),("guest","10.2.80.10 22",0,"portal SSH"),("guest","10.2.20.10 443",0,"student PC"),("guest",E,0,"Envoy"),("guest","10.1.70.10 8001",0,"app directly")]
C="import socket,sys;socket.create_connection((sys.argv[1],int(sys.argv[2])),4)"
def go(t):
    r=subprocess.run(["ip","netns","exec",t[0],"python3","-c",C,*t[1].split()],capture_output=True).returncode==0
    return f"{'PASS' if r==bool(t[2]) else 'FAIL'} {t[0]:8}{t[3]:18}{'open' if r else 'blocked'}",r==bool(t[2])
with f.ThreadPoolExecutor(7) as x: R=list(x.map(go,T))
L=[l for l,_ in R];h=(len(L)+1)//2;print("\n".join(f"{a:40}{b}" for a,b in zip(L[:h],L[h:]+[""]))); print(f"{sum(o for _,o in R)} of {len(R)} pass")
