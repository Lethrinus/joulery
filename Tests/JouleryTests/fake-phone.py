"""Stands in for usbmuxd and one paired iPhone: `fake-phone.py <socket> <folder with certificates> [stranger|stubborn]`."""
import plistlib, socket, ssl, struct, sys, threading

path, folder, mode = sys.argv[1], sys.argv[2], (sys.argv + [''])[3]
read = lambda name: open(f'{folder}/{name}', 'rb').read()
WIFI = {'on': False}


def take(line, count):
    data = b''
    while len(data) < count:
        more = line.recv(count - len(data))
        if not more:
            raise ConnectionError
        data += more
    return data


def phone(line):
    def get():
        return plistlib.loads(take(line, struct.unpack('>I', take(line, 4))[0]))

    def put(answer):
        body = plistlib.dumps(answer)
        line.sendall(struct.pack('>I', len(body)) + body)

    values = {
        ('com.apple.mobile.battery', None): {'BatteryCurrentCapacity': 64, 'BatteryIsCharging': True},
        (None, 'DeviceName'): 'Test iPhone', (None, 'DeviceClass'): 'iPhone',
    }
    assert get()['HostID'] == 'HOST'
    put({'SessionID': 'S', 'EnableSessionSSL': True})
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    side = 'stranger' if mode == 'stranger' else 'device'
    tls.load_cert_chain(f'{folder}/{side}.pem', f'{folder}/{side}.key')
    tls.load_verify_locations(f'{folder}/host.pem')
    tls.verify_mode = ssl.CERT_REQUIRED
    line = tls.wrap_socket(line, server_side=True)
    while True:
        asked = get()
        if asked['Request'] == 'GetValue':
            where = (asked.get('Domain'), asked.get('Key'))
            put({'Value': WIFI['on'] if where[1] == 'EnableWifiConnections' else values[where]})
        elif asked['Request'] == 'SetValue':
            WIFI['on'] = asked['Value'] and mode != 'stubborn'
            put({})
        else:
            put({})
            return


def serve(line):
    try:
        while True:
            size = struct.unpack('<I', take(line, 16)[:4])[0]
            asked = plistlib.loads(take(line, size - 16))
            kind, answer = asked['MessageType'], {'MessageType': 'Result', 'Number': 0}
            if kind == 'ListDevices':
                about = lambda how: {'SerialNumber': 'PHONE', 'ConnectionType': how}
                answer = {'DeviceList': [{'DeviceID': 7, 'Properties': about('Network')}, {'DeviceID': 8, 'Properties': about('USB')}]}
            elif kind == 'ReadPairRecord':
                answer = {'PairRecordData': plistlib.dumps({
                    'HostID': 'HOST', 'SystemBUID': 'BUS', 'HostCertificate': read('host.pem'),
                    'HostPrivateKey': read('host.key'), 'DeviceCertificate': read('device.pem')})}
            elif kind == 'Connect':
                assert asked['PortNumber'] == socket.htons(62078) and asked['DeviceID'] == 8
            body = plistlib.dumps(answer)
            line.sendall(struct.pack('<IIII', 16 + len(body), 1, 8, 1) + body)
            if kind == 'Connect':
                return phone(line)
    except (ConnectionError, ssl.SSLError):
        pass
    finally:
        line.close()


server = socket.socket(socket.AF_UNIX)
server.bind(path)
server.listen()
print('ready', flush=True)
while True:
    threading.Thread(target=serve, args=(server.accept()[0],), daemon=True).start()
