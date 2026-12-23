#!/usr/bin/python3
"""Run the real sd-bus client against disposable private-bus MCE/systemd peers."""
import json
import os
from pathlib import Path
import select
import signal
import subprocess
import sys
import tempfile
import time


def serve(role, mode):
    import gi
    gi.require_version('Gio', '2.0')
    from gi.repository import Gio, GLib
    bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    name = 'org.freedesktop.systemd1' if role == 'systemd' else 'com.nokia.mce'
    reply = bus.call_sync('org.freedesktop.DBus', '/org/freedesktop/DBus',
                          'org.freedesktop.DBus', 'RequestName',
                          GLib.Variant('(su)', (name, 4)), GLib.VariantType('(u)'),
                          Gio.DBusCallFlags.NONE, 500, None)
    assert reply.unpack() == (1,)
    methods = '<method name="Get"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/></method>'
    if role == 'mce':
        methods = ''.join(f'<method name="{method}"/>' for method in (
            'req_display_state_on', 'req_display_blanking_pause', 'req_display_cancel_blanking_pause'))
        methods += '<method name="get_display_status"><arg type="s" direction="out"/></method>'
    interface = 'org.freedesktop.DBus.Properties' if role == 'systemd' else 'com.nokia.mce.request'
    path = '/org/freedesktop/systemd1/unit/droid_2dhal_2dinit_2eservice' if role == 'systemd' else '/com/nokia/mce/request'
    info = Gio.DBusNodeInfo.new_for_xml(f'<node><interface name="{interface}">{methods}</interface></node>')
    state = dict(on=False, pause=False, status_queries=0)
    held = []

    def handle(connection, sender, object_path, iface, method, parameters, invocation):
        del connection, sender, object_path, iface, parameters
        print(json.dumps(dict(role=role, method=method, owner=bus.get_unique_name())), flush=True)
        if role == 'systemd':
            value = 'activating' if mode == 'android-active' else 'inactive'
            invocation.return_value(GLib.Variant('(v)', (GLib.Variant('s', value),)))
        elif method == 'req_display_state_on':
            if mode == 'crash-on':
                os._exit(12)
            if mode == 'hang-on':
                held.append(invocation)
                return
            state['on'] = True
            invocation.return_value(GLib.Variant('()', ()))
        elif method == 'req_display_blanking_pause':
            state['pause'] = True
            invocation.return_value(GLib.Variant('()', ()))
        elif method == 'req_display_cancel_blanking_pause':
            state['pause'] = False
            invocation.return_value(GLib.Variant('()', ()))
        else:
            assert method == 'get_display_status'
            state['status_queries'] += 1
            on = state['on'] and state['pause'] and (mode != 'settling' or state['status_queries'] >= 3)
            invocation.return_value(GLib.Variant('(s)', ('on' if on else 'off',)))

    bus.register_object(path, info.interfaces[0], handle, None, None)
    print('SERVER_READY=' + bus.get_unique_name(), flush=True)
    GLib.MainLoop().run()


def main(client):
    cases = ['ready', 'owner-delayed', 'restart-on', 'settling', 'owner-absent', 'hang-on', 'android-active']
    for case in cases:
        with tempfile.TemporaryDirectory(prefix='marble-boot-readiness-ipc.', dir='/tmp') as temporary:
            processes = []
            outputs = []

            def start(argv, env=None):
                process = subprocess.Popen(argv, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
                processes.append(process)
                return process

            def line(process):
                assert select.select([process.stdout], [], [], 3)[0], 'peer ready timeout'
                text = process.stdout.readline().strip()
                assert text, 'peer exited: ' + str(process.poll())
                return text

            try:
                daemon = start(['dbus-daemon', '--session', '--nofork', '--print-address=1',
                                '--address=unix:path=' + temporary + '/bus'])
                address = line(daemon)
                assert address.startswith('unix:path=' + temporary + '/bus')
                env = dict(os.environ, DBUS_SYSTEM_BUS_ADDRESS=address)

                def peer(role, mode='ready'):
                    process = start([sys.executable, __file__, '--server', role, mode], env)
                    assert line(process).startswith('SERVER_READY=')
                    return process

                peer('systemd', case)
                if case not in ('owner-absent', 'owner-delayed'):
                    mce = peer('mce', {'restart-on': 'crash-on', 'settling': 'settling', 'hang-on': 'hang-on'}.get(case, 'ready'))
                expected = 'unavailable' if case in ('owner-absent', 'hang-on', 'android-active') else 'ready'
                seconds = 1.8 if expected == 'ready' else 0.7
                test = start([str(client), str(seconds), expected], env)
                if case == 'owner-delayed':
                    time.sleep(0.6)
                    peer('mce')
                if case == 'restart-on':
                    assert mce.wait(timeout=2) == 12
                    peer('mce')
                result = test.communicate(timeout=4)[0]
                assert test.returncode == 0, (case, test.returncode, result)
                assert 'ipc_readiness=' + expected in result
                for process in processes:
                    if process is test:
                        continue
                    if process.poll() is None:
                        process.send_signal(signal.SIGTERM)
                    text = process.communicate(timeout=2)[0]
                    outputs.extend(text.splitlines())
                if case == 'android-active':
                    assert not any('"role": "mce"' in row for row in outputs)
                if expected == 'ready':
                    assert any('req_display_cancel_blanking_pause' in row for row in outputs)
                print(json.dumps(dict(case=case, result=result.strip(), peer_events=outputs)), flush=True)
            finally:
                for process in reversed(processes):
                    if process.poll() is None:
                        process.kill()
                    process.wait(timeout=2)
    print('boot_readiness_ipc_tests=ready|groups=7|client=real-sd-bus|MCE=private-Gio-peer|bus=private-dbus-daemon|real_clock=1|phone_access=0')


if __name__ == '__main__':
    if len(sys.argv) == 4 and sys.argv[1] == '--server':
        serve(sys.argv[2], sys.argv[3])
    elif len(sys.argv) == 2:
        main(Path(sys.argv[1]).resolve())
    else:
        raise SystemExit('usage: test-readiness-ipc.py CLIENT')
