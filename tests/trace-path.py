# Shows where packets to Site A stop, router by router. No sudo needed. Usage: python3 trace-path.py
# TTL 1 = your own router answers, TTL 2 = VyOS-A answers, TTL 64 = the service answers. "silence" = lost or dropped there.
import socket,struct,sys,time
from concurrent.futures import ThreadPoolExecutor
def probe(a):
    name,ip,port,ttl,proto=a
    s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM if proto=="udp" else socket.SOCK_STREAM)
    s.setsockopt(socket.IPPROTO_IP,socket.IP_TTL,ttl); s.setsockopt(socket.IPPROTO_IP,11,1); s.setblocking(False)
    try:
        s.connect((ip,port))
        if proto=="udp": s.send(b"\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00\x03lms\x06campus\x08internal\x00\x00\x01\x00\x01")
    except BlockingIOError: pass
    end=time.time()+3
    while time.time()<end:
        try:
            d,anc,f,_=s.recvmsg(512,512,0x2000)
            for l,t,c in anc:
                if t==11: e,o,ty,code=struct.unpack("IBBB",c[:7]); return (a,f"{socket.inet_ntoa(c[20:24])} says ICMP type {ty} code {code}")
        except BlockingIOError: pass
        if proto=="udp":
            try: s.recv(512); return (a,"ANSWER")
            except (BlockingIOError,OSError): pass
        else:
            try: s.getpeername(); return (a,"CONNECTED")
            except OSError: pass
        time.sleep(.05)
    return (a,"silence")
T=[(n,i,p,t,pr) for n,i,p,pr in (("Envoy","10.1.60.10",443,"tcp"),("posture","10.1.60.20",8443,"tcp"),("DNS","10.1.60.53",53,"udp"),("app (blocked)","10.1.70.10",8001,"tcp")) for t in (1,2,3,64)]
with ThreadPoolExecutor(16) as ex:
    for a,r in ex.map(probe,T): print(f"{a[0]:14} {a[1]}:{a[2]:<5} TTL {a[3]:<3} {r}")
