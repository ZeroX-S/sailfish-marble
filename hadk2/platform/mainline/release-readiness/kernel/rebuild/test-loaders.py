"""Host only. Ensure source tampering and a partial output cannot be accepted."""
from pathlib import Path
import json,shutil,sys,tempfile,unittest
import loaders

class TestInputs(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir=Path(tmp.name)
        shutil.copytree(source/'old-root',self.dir/'old-root')
        shutil.copy(source/'current-boundaries.log',self.dir)
    def reject(self):
        with self.assertRaises(ValueError):loaders.check_inputs(self.dir)
    def test_guard(self):
        p=self.dir/'old-root/usr/libexec/marble-kgsl-ready/prepare-sidecar-hwc2-lxc.sh'
        p.write_text(p.read_text().replace('7.2.8','7.2.9'))
        self.reject()
    def test_mode(self):
        p=self.dir/'old-root/usr/share/marble-native-aw88263s/SHA256SUMS'
        p.chmod(0o777)
        self.reject()
    def test_missing_manifest(self):
        (self.dir/'old-root/usr/share/marble-halium/physical-radio/typec-modules.sha256').unlink()
        self.reject()
    def test_link(self):
        p=self.dir/'old-root/usr/libexec/marble-halium-modem/modem-radio.sh'
        target=self.dir/'redirect'
        p.rename(target);p.symlink_to(target)
        self.reject()
    def test_inventory(self):
        p=self.dir/'current-boundaries.log'
        p.write_text(p.read_text().replace('payload|','file|',1))
        self.reject()
    def test_wrong_kernel(self):
        (self.dir/'coverage.json').write_text(json.dumps({'release':'7.2.8'}))
        with self.assertRaises(ValueError):loaders.inspect(self.dir,self.dir,self.dir/'do-not-create')
        self.assertFalse((self.dir/'do-not-create').exists())
    def test_expected(self):
        report=loaders.inspect(self.dir)
        self.assertEqual(report['guard_tests'],105)
        self.assertEqual(report['hash_edges'],3)
        self.assertEqual(report['module_references'],148)
        self.assertEqual(report['module_names'],83)
        self.assertEqual(report['bundled_files'],98)
        self.assertFalse(report['staged'])
if __name__=='__main__':
    source=Path(sys.argv.pop(1));unittest.main(verbosity=2)
