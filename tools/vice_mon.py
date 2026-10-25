"""Send commands to a VICE text monitor (x64sc -remotemonitor) and print the replies.

Usage:  python tools/vice_mon.py [-p PORT] [-s] "cmd" ["cmd" ...]
Resumes the emulator afterwards unless -s (stay in the monitor) is given.
"""
import socket
import sys


def main():
    args = sys.argv[1:]
    port, stay = 6510, False
    if args[:1] == ["-p"]:
        port, args = int(args[1]), args[2:]
    if args[:1] == ["-s"]:
        stay, args = True, args[1:]
    s = socket.create_connection(("127.0.0.1", port), timeout=5)

    def read(wait):
        s.settimeout(wait)
        out = b""
        try:
            while chunk := s.recv(65536):
                out += chunk
        except socket.timeout:
            pass
        return out.decode("ascii", "replace")

    read(0.3)
    for c in args:
        s.sendall((c + "\n").encode())
        print(read(1.5))
    if not stay:
        s.sendall(b"x\n")
    s.close()


if __name__ == "__main__":
    main()
