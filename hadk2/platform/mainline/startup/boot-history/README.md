# Recent boot results

The path unit watches publication of the R3 result under /run. A single timer at 90 seconds covers fast boots, missed notifications and the late state of seven services. Neither the phone UI nor Android waits for this helper. Boot configuration, early display and service order stay unchanged.

The collector stores at most eight boot IDs in /var/lib/marble-boot-history. Files use mode 0600 in a root-owned 0700 directory. Repeated snapshots for a boot replace that record atomically. The sequence does not depend on the clock after a cold start. A missing or invalid result is explicit and cannot replace a prior valid one for the same boot. Only whitelisted fields, graphics readiness/error timing, power-management and AHB counts are retained. No raw dmesg, user messages, screenshots or media are stored. Kernel counts describe the buffer at collection time.

~~~sh
python3 test.py
bash build.sh "$NEW_OUTPUT"
~~~

The system package provides links in paths.target.wants and timers.target.wants. The installed systemd 238 can label the units disabled in the absence of administrator-level links. Check the targets' Wants property, the two links and the timer/path states. The timer is expected to reach elapsed. Removal stops only these units and leaves existing history available for review.

[Current boot trial](../../../../../../work/marble-mainline/daily-after11-20261218/boot/apply.log)
