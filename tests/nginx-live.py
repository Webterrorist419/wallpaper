"""Local QA against an installed nginx only: verified TLS, explicit 127.0.0.1 TCP destination."""
import hashlib
import http.client
import json
import socket
import ssl
import sys

cert=sys.argv[1]
domain='wallpaper.kelvorian.online'
context=ssl.create_default_context(cafile=cert)
class LocalHTTPS(http.client.HTTPSConnection):
    def connect(self):
        sock=socket.create_connection(('127.0.0.1',443),timeout=10)
        self.sock=context.wrap_socket(sock,server_hostname=domain)

def request(path,method='GET',headers=None):
    c=LocalHTTPS(domain,context=context,timeout=10)
    c.request(method,path,headers=headers or {})
    r=c.getresponse();body=r.read();result=(r.status,dict((k.lower(),v) for k,v in r.getheaders()),body);c.close();return result

status,headers,body=request('/en/')
assert status==200 and b'https://wallpaper.kelvorian.online/en/' in body
assert headers['x-content-type-options']=='nosniff'
assert "script-src 'self'" in headers['content-security-policy']
assert 'no-cache' in headers['cache-control']
assert request('/en/','HEAD')[2]==b''
for path in ['/incoming/','/state/','/scripts/','/config/site.json','/backups/','/missing-path/']:
    assert request(path)[0]==404,path
for method in ['POST','PUT','PATCH','DELETE']:
    assert request('/en/',method)[0]==405,method
manifest=json.loads(request('/data/wallpapers.json')[2])
w=json.loads(request(manifest['pages'][0])[2])[0]
status,headers,body=request(w['original'])
assert status==200 and hashlib.sha256(body).hexdigest()==w['sha256']
assert 'immutable' in headers['cache-control']
assert 'content-security-policy' in headers
status,headers,body=request(w['original'],headers={'Range':'bytes=0-31'})
assert status==206 and len(body)==32
assert request(w['thumbnailSmall'])[0]==200
print('PASS real nginx HTTPS: verified certificate, canonical, security headers, cache, HEAD, original SHA-256, Range, small thumbnail, private paths, 404 and 405')
