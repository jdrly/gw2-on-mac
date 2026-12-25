#!/usr/bin/env python3
"""The stand-ins for ArenaNet's installer and its address (scripts/sandbox/arenanet.sh).

  arenanet-fixture.py sign <pe> <certificate> <key> <out> [<more certificates>...]
      <pe> with an Authenticode signature (sha256) by <certificate>, the others next to it in there
  arenanet-fixture.py serve <folder> <certificate> <key>
      https on a free port of localhost, http on another; both go to <folder>/ports once they
      listen, and each request of the http one to <folder>/http.log. /to/<x> leads to /<x>, /plain/<x>
      to <x> over http, /big claims 300 MB, and the rest are <folder>'s files. HEAD is a 404, as
      ArenaNet's
"""
import hashlib, http.server, os, ssl, struct, subprocess, sys, threading


def tlv(tag, *parts):
    body = b"".join(parts)
    n = len(body)
    if n < 128:
        return bytes([tag, n]) + body
    size = (n.bit_length() + 7) // 8
    return bytes([tag, 0x80 | size]) + n.to_bytes(size, "big") + body


def oid(text):
    a, b, *rest = map(int, text.split("."))
    out = bytes([a * 40 + b])
    for v in rest:
        part = [v & 127]
        while v > 127:
            v >>= 7
            part.append(v & 127 | 128)
        out += bytes(reversed(part))
    return tlv(6, out)


def openssl(*args, data=None):
    return subprocess.run(["/usr/bin/openssl", *args], input=data, stdout=subprocess.PIPE, check=True).stdout


def inside(der):
    """The elements in the SEQUENCE der, each with its header"""
    def body(at):
        n = der[at + 1]
        if n < 128:
            return at + 2, at + 2 + n
        start = at + 2 + (n & 127)
        return start, start + int.from_bytes(der[at + 2:start], "big")
    at, end = body(0)
    out = []
    while at < end:
        out.append(der[at:body(at)[1]])
        at = body(at)[1]
    return out


def sign(pe, cert, key, out, *more):
    data = bytearray(open(pe, "rb").read())
    data += bytes(-len(data) % 8)
    opt = struct.unpack_from("<I", data, 60)[0] + 24
    checksum, entry = opt + 64, opt + 112 + 32
    digest = hashlib.sha256(data[:checksum] + data[checksum + 4:entry] + data[entry + 8:]).digest()
    sha256 = tlv(48, oid("2.16.840.1.101.3.4.2.1"), tlv(5))
    # SpcIndirectDataContent: SpcPeImageData, then the PE's digest
    spc = (tlv(48, oid("1.3.6.1.4.1.311.2.1.15"), tlv(48, tlv(3, b"\0"))) + tlv(48, sha256, tlv(4, digest)))
    attrs = (tlv(48, oid("1.2.840.113549.1.9.3"), tlv(49, oid("1.3.6.1.4.1.311.2.1.4")))
             + tlv(48, oid("1.2.840.113549.1.9.4"), tlv(49, tlv(4, hashlib.sha256(spc).digest()))))
    signature = openssl("dgst", "-sha256", "-sign", key, data=tlv(49, attrs))
    certs = [openssl("x509", "-in", c, "-outform", "DER") for c in (cert, *more)]
    # (a certificate's fields: version, serial number, algorithm, issuer)
    fields = inside(inside(certs[0])[0])
    signer = tlv(48, tlv(2, b"\1"), tlv(48, fields[3], fields[1]), sha256, tlv(160, attrs),
                 tlv(48, oid("1.2.840.113549.1.1.1"), tlv(5)), tlv(4, signature))
    signed = tlv(48, tlv(2, b"\1"), tlv(49, sha256),
                 tlv(48, oid("1.3.6.1.4.1.311.2.1.4"), tlv(160, tlv(48, spc))),
                 tlv(160, *certs), tlv(49, signer))
    table = tlv(48, oid("1.2.840.113549.1.7.2"), tlv(160, signed))
    table += bytes(-len(table) % 8)
    struct.pack_into("<II", data, entry, len(data), len(table) + 8)
    with open(out, "wb") as f:
        f.write(bytes(data) + struct.pack("<IHH", len(table) + 8, 0x200, 2) + table)


def serve(folder, cert, key):
    class Handler(http.server.BaseHTTPRequestHandler):
        def do_HEAD(self):
            self.send_error(404)

        def do_GET(self):
            path = self.path.lstrip("/")
            if self.server is plain:
                with open(os.path.join(folder, "http.log"), "a") as f:
                    f.write(path + "\n")
            to = path.partition("/")[2]
            if path.startswith(("to/", "plain/")):
                self.send_response(302)
                self.send_header("Location", "http://localhost:%d/%s" % (plain.server_port, to) if path.startswith("plain/") else "/" + to)
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            file = os.path.join(folder, os.path.basename(path))
            if path != "big" and not os.path.isfile(file):
                self.send_error(404)
                return
            body = b"" if path == "big" else open(file, "rb").read()
            self.send_response(200)
            self.send_header("Content-Length", "300000000" if path == "big" else str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass

    plain = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    tls = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(cert, key)
    tls.socket = context.wrap_socket(tls.socket, server_side=True)
    threading.Thread(target=plain.serve_forever, daemon=True).start()
    with open(os.path.join(folder, "ports.new"), "w") as f:
        f.write("%d %d\n" % (tls.server_port, plain.server_port))
    os.rename(os.path.join(folder, "ports.new"), os.path.join(folder, "ports"))
    tls.serve_forever()


{"sign": sign, "serve": serve}[sys.argv[1]](*sys.argv[2:])
