# Opens the given TCP ports, to stand in for real services.
import socket,sys,threading,time
def tcp(p):
    s=socket.create_server(("0.0.0.0",p),backlog=50)
    while True: s.accept()[0].close()
for p in map(int,sys.argv[1:]): threading.Thread(target=tcp,args=(p,),daemon=True).start()
time.sleep(9e6)
