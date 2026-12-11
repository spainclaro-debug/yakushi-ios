#!/usr/bin/env python3
"""Helpers to talk to the jailbroken iPhone over USB SSH."""
import os, sys, tarfile, io, time, posixpath
import paramiko

HOST, PORT, USER, PASS = "127.0.0.1", 2222, "root", "alpine"


def connect(timeout=15):
    c = paramiko.SSHClient()
    c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    c.connect(HOST, port=PORT, username=USER, password=PASS, timeout=timeout,
              allow_agent=False, look_for_keys=False)
    return c


def run(client, cmd, timeout=60, data=None):
    """Run a command, return (rc, stdout, stderr)."""
    i, o, e = client.exec_command(cmd, timeout=timeout)
    if data is not None:
        i.write(data)
        i.flush()
        i.channel.shutdown_write()
    out = o.read().decode("utf-8", "replace")
    err = e.read().decode("utf-8", "replace")
    return o.channel.recv_exit_status(), out, err


def put_tree(client, local_dir, remote_dir):
    """Tar a local directory and extract it on the device."""
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as tf:
        tf.add(local_dir, arcname=os.path.basename(local_dir.rstrip("/")))
    payload = buf.getvalue()
    rc, out, err = run(client, f"mkdir -p {remote_dir} && rm -rf {remote_dir}/{os.path.basename(local_dir.rstrip('/'))} && tar xzf - -C {remote_dir}",
                       timeout=180, data=payload)
    return rc, out, err


def sign_and_register(client, app_path):
    """ldid-sign every Mach-O in the bundle, then refresh the icon cache."""
    cmds = [
        f"find {app_path} -type f -perm -u+x -exec /var/jb/usr/bin/ldid -S {{}} \\; 2>&1",
        "uicache -a 2>&1 || uicache -p " + app_path + " 2>&1",
    ]
    outs = []
    for c in cmds:
        rc, out, err = run(client, c, timeout=90)
        outs.append((rc, out.strip(), err.strip()))
    return outs


def find_container(client, bundle_id):
    rc, out, err = run(client, f"/var/jb/usr/bin/plutil -extract CFBundleIdentifier raw {bundle_id} 2>/dev/null; "
                               f"ls -dt /var/mobile/Containers/Data/Application/*/ 2>/dev/null | head -1")
    return out.strip()


def launch(client, bundle_id):
    for cmd in (f"uiopen --bundleid {bundle_id}", f"open {bundle_id}",
                f"launchctl asuser 501 open {bundle_id}"):
        rc, out, err = run(client, cmd + " 2>&1", timeout=30)
        if rc == 0 and not out.strip():
            return cmd, out, err
    return None, out, err


if __name__ == "__main__":
    c = connect()
    for cmd in sys.argv[1:]:
        rc, out, err = run(c, cmd)
        print(f"$ {cmd}\n[{rc}] {out}{err}")
    c.close()
