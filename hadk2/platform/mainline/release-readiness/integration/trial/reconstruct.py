"""Undo trial changes in scratch. Open the old pair last for byte comparison."""
from engine import *

NEW_BOOT='e48c5a7604dd0c93b932cff45693af08deb7997860ccf0c5cc0b47184ef42f16'
NEW_FIT='3091ed81b687e638378c1b38541f3c5b575c7243e342fd2b3ddf4a1a87598493'
def restore(d):
    w=work(d)
    src=d/'pair1'
    with tempfile.TemporaryDirectory(prefix='.recover-',dir=d) as tmp:
        scratch=Path(tmp)
        init=checked(w/'early-log-20261219/staged/init.preview',INIT)
        args=checked(d/'derived/cmdline','1bb4524c9cefc27cf016fc46a020d76a64bb642d6ec0ef5cf771278e0c3b94ed')[:-1]
        prior=transform(src,scratch,(NEW_FIT,NEW_BOOT),args,init,True)
        need(prior['fit']==IMAGE and prior['boot']==PAIR and prior['spare']==275812,'restore')
        need(prior['cmdline']==PROC_ORIG and prior['loader']==OLD_LOADER and prior['board']==BASE_BOARD,'components')
        # Both old images are only comparators. Nothing is copied out of them.
        for key in [FITFILE,BOOTFILE]:
            with (w/'early-log-20261219/bundle1'/key).open('rb') as old,(scratch/key).open('rb') as new:
                while True:
                    b=old.read(1048576)
                    need(new.read(1048576)==b,key)
                    if not b:break
                    time.sleep(.021)
    need(not scratch.exists(),'cleanup')
    return dict(old=prior,source_boot=NEW_BOOT,source_fit=NEW_FIT,old_init=INIT,byte_match=True,temp_removed=True,
                current_partition_restored=False,hardware_contact=False)
if __name__=='__main__':
    os.umask(0o077)
    print(json.dumps(restore(Path(sys.argv[1]).absolute()),sort_keys=True,indent=2))
