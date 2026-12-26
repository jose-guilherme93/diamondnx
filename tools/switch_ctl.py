#!/usr/bin/env python3
"""Minimal Switch control via sys-botbase (6000), ftpsrv (5000), Sphaira nxlink (28280)."""
import socket, struct, time, zlib, ftplib, sys, os, json

IP = os.environ.get('SWITCH_IP', '192.168.100.55')
BOT_PORT = 6000
FTP_PORT = 5000
FTP_USER = os.environ.get('SWITCH_FTP_USER', 'switch')
FTP_PASS = os.environ.get('SWITCH_FTP_PASS', 'aC4OTNMWijnfYZu2')

class Bot:
    def __init__(self, ip=IP):
        self.ip = ip
        self.sock = None
        self.buf = b''
    def connect(self, timeout=4):
        if self.sock is not None:
            return
        self.sock = socket.create_connection((self.ip, BOT_PORT), timeout=timeout)
        self.sock.settimeout(1.0)
    def close(self):
        try:
            if self.sock: self.sock.close()
        except Exception: pass
        self.sock = None; self.buf = b''
    def send(self, cmd):
        self.connect()
        self.sock.sendall((cmd + '\r\n').encode())
    def query(self, cmd, timeout=5.0):
        self.connect()
        self.sock.sendall((cmd + '\r\n').encode())
        end = time.time() + timeout
        while time.time() < end:
            if b'\n' in self.buf:
                line, self.buf = self.buf.split(b'\n', 1)
                return line.rstrip(b'\r').decode('latin1')
            try:
                d = self.sock.recv(65536)
            except socket.timeout:
                continue
            if not d:
                raise RuntimeError('sys-botbase closed connection')
            self.buf += d
        raise RuntimeError('sys-botbase timeout: ' + cmd)
    def sync(self, timeout=8.0):
        return self.query('getVersion', timeout)
    def click(self, b, wait=0.15):
        self.send('click ' + b)
        time.sleep(wait)
        self.sync()
    def press(self, b):
        self.send('press ' + b)
    def release(self, b):
        self.send('release ' + b)
    def seq(self, steps):
        for st in steps:
            kind = st[0]
            if kind == 'w':
                time.sleep(st[1])
            elif kind == 'click':
                self.click(st[1]); time.sleep(0.08)
            elif kind == 'press':
                self.press(st[1]); time.sleep(0.05)
            elif kind == 'release':
                self.release(st[1]); time.sleep(0.05)
            elif kind == 'sync':
                self.sync()
        self.sync()
    def screenshot(self, path):
        hexs = self.query('pixelPeek', timeout=25)
        if not hexs or len(hexs) < 2000:
            raise RuntimeError('pixelPeek refused: ' + hexs[:100])
        data = bytes.fromhex(hexs)
        with open(path, 'wb') as f: f.write(data)
        return len(data)
    def status(self):
        try:
            ver = self.query('getVersion', 4)
        except Exception as e:
            ver = 'ERR ' + str(e)
        try:
            tid = self.query('getTitleID', 4)
        except Exception as e:
            tid = 'ERR'
        return ver, tid

def ftp_open():
    f = ftplib.FTP()
    f.connect(IP, FTP_PORT, timeout=10)
    f.login(FTP_USER, FTP_PASS)
    return f

def ftp_get(remote, local=None):
    f = ftp_open()
    out = []
    f.retrbinary('RETR ' + remote, out.append)
    f.quit()
    data = b''.join(out)
    if local:
        with open(local, 'wb') as fh: fh.write(data)
    return data

def ftp_put(local, remote):
    f = ftp_open()
    with open(local, 'rb') as fh:
        f.storbinary('STOR ' + remote, fh, blocksize=65536)
    f.quit()

def nxlink_send(local, sd_path=None, args=None, status_timeout=15.0):
    data = open(local, 'rb').read()
    if sd_path is None:
        name = os.path.basename(local)
    elif sd_path.startswith('/switch/'):
        name = sd_path[len('/switch/'):]
    elif sd_path.startswith('sdmc:/'):
        name = sd_path
    else:
        name = os.path.basename(local)
    s = socket.create_connection((IP, 28280), timeout=5)
    s.settimeout(status_timeout)
    try:
        nb = name.encode()
        s.sendall(struct.pack('<I', len(nb)) + nb + struct.pack('<I', len(data)))
        def recv_exact(n, timeout):
            s.settimeout(timeout)
            buf = b''
            while len(buf) < n:
                d = s.recv(n - len(buf))
                if not d: raise RuntimeError('nxlink closed')
                buf += d
            return buf
        r1 = struct.unpack('<i', recv_exact(4, status_timeout))[0]
        if r1 != 0:
            raise RuntimeError('netloader refused: %d' % r1)
        z = zlib.compress(data, 6)
        CH = 16384
        for i in range(0, len(z), CH):
            part = z[i:i+CH]
            s.sendall(struct.pack('<I', len(part)) + part)
        r2 = struct.unpack('<i', recv_exact(4, 60.0))[0]
        if r2 != 0:
            raise RuntimeError('netloader transfer error: %d' % r2)
        ab = b''
        for a in (args or []):
            ab += str(a).encode() + b'\0'
        s.sendall(struct.pack('<I', len(ab)) + ab)
        return len(data), len(z)
    finally:
        try: s.close()
        except Exception: pass

if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'status'
    if cmd == 'status':
        b = Bot(); print(b.status())
    elif cmd == 'shot':
        b = Bot(); print('shot bytes', b.screenshot(sys.argv[2]))
    elif cmd == 'seq':
        b = Bot(); b.seq(json.loads(sys.argv[2])); print('ok')
    elif cmd == 'get':
        data = ftp_get(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)
        print('got', len(data))
    elif cmd == 'launch':
        print(nxlink_send(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None))
    elif cmd == 'cmd':
        b = Bot(); print(b.query(' '.join(sys.argv[2:])))
