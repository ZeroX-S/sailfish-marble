#!/usr/bin/env python3
"""Fetch the pinned Sailfish SDK RPMs into a private directory; never install."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import re
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('output', type=Path)
args = parser.parse_args()
manifest = Path(__file__).with_name('gst-baseline') / 'sailfish-5.3.0.26-inputs.json'
records = json.loads(manifest.read_text())
assert len(records) == 32
args.output.mkdir(parents=True, exist_ok=True)

def fetch(record):
    assert re.fullmatch(r'[0-9a-f]{64}', record['sha256'])
    assert record['path'].startswith('oss/aarch64/') and '..' not in Path(record['path']).parts
    destination = args.output / Path(record['path']).name
    if not destination.exists() or hashlib.sha256(destination.read_bytes()).hexdigest() != record['sha256']:
        subprocess.run([
            'curl', '-fsSL', '--connect-timeout', '8', '--max-time', '40',
            '--retry', '2', '--retry-all-errors',
            'https://releases.jolla.com/releases/5.3.0.26/jolla/aarch64/' + record['path'],
            '-o', str(destination),
        ], check=True, timeout=140)
    assert hashlib.sha256(destination.read_bytes()).hexdigest() == record['sha256']
    return record['name']

with ThreadPoolExecutor(max_workers=4) as pool:
    for name in pool.map(fetch, records):
        print('gst_sdk_input=verified|package=' + name, flush=True)
print('gst_sdk_inputs=ready|packages=32|release=5.3.0.26|mode=download-only')
