#!/usr/bin/env python3
"""Fetch exact userspace development inputs named by the pinned 5.3.0.22 RPM-MD."""
import configparser
import gzip
import hashlib
from pathlib import Path
import subprocess
import urllib.request
import xml.etree.ElementTree as ET

WORK = Path('/var/lib/marble-hadk/build-peripherals-p1p2')
PACKAGES = {'alsa-lib-devel', 'qt5-qtcore-devel', 'qt5-qtdbus-devel', 'libresourceqt-qt5-devel'}


def download(url, path, sha):
    if not path.exists():
        with urllib.request.urlopen(url, timeout=60) as response:
            path.write_bytes(response.read())
    if hashlib.sha256(path.read_bytes()).hexdigest() != sha:
        raise ValueError(f'Checksum mismatch: {path}')


def main():
    root = WORK / 'fixture'
    rpms = WORK / 'rpms'
    headers = WORK / 'headers'
    rpms.mkdir(exist_ok=True)
    headers.mkdir(exist_ok=True)
    found = set()
    for metadata in (root / 'var/cache/zypp/raw').glob('*/repodata/*primary.xml.gz'):
        repo = metadata.parents[1].name
        cfg = configparser.ConfigParser()
        cfg.read(root / f'etc/zypp/repos.d/{repo}.repo')
        for _, pkg in ET.iterparse(gzip.open(metadata), events=['end']):
            if not pkg.tag.endswith('}package'):
                continue
            name = pkg.findtext('{*}name')
            if name in PACKAGES:
                href = pkg.find('{*}location').get('href')
                rpm = rpms / Path(href).name
                download(cfg[repo]['baseurl'] + href, rpm, pkg.findtext('{*}checksum'))
                with rpm.open('rb') as src, (WORK / 'headers.cpio').open('wb') as out:
                    subprocess.run(['chroot', root, 'rpm2cpio', '-'], stdin=src, stdout=out, check=True)
                with (WORK / 'headers.cpio').open('rb') as src:
                    subprocess.run(['cpio', '-idmu', '--quiet'], stdin=src, cwd=headers, check=True)
                found.add(name)
            pkg.clear()
    if found != PACKAGES:
        raise ValueError(f'Missing build packages: {PACKAGES - found}')
    base = 'https://raw.githubusercontent.com/alsa-project/alsa-ucm-conf/v1.2.13/ucm2/'
    download(base + 'ucm.conf', WORK / 'upstream-ucm.conf', '3061aa94a092c143a5fbfbc81315ceb98538df9d82e51855f1d74e39f6414c3a')
    download(base + 'lib/generic.conf', WORK / 'upstream-generic.conf', '80b658f282f679b98465e65d6b9139029a205e6415d3edb6279528c1abd07de6')


if __name__ == '__main__':
    main()
