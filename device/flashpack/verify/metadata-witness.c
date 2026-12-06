/* SPDX-License-Identifier: GPL-2.0-or-later */
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/xattr.h>
#include <unistd.h>

int main(void)
{
    struct stat identity, hardlink;
    char symlink[32], attr[32];
    const unsigned char cap[] = {
        1,0,0,2, 0,32,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0
    };
    const unsigned char acl[] = {
        2,0,0,0, 1,0,6,0,255,255,255,255, 2,0,4,0,162,134,1,0,
        4,0,0,0,255,255,255,255, 16,0,4,0,255,255,255,255,
        32,0,0,0,255,255,255,255
    };
    if (chdir("/inspect/usr/share"))
        return 1;
    if (lstat("identity", &identity) || identity.st_uid != 100000 ||
        identity.st_gid != 100001 || (identity.st_mode & 0777) != 0640)
        return fprintf(stderr, "numeric ownership or mode differs\n"), 1;
    if (lstat("hardlink", &hardlink) || identity.st_ino != hardlink.st_ino ||
        identity.st_dev != hardlink.st_dev || identity.st_nlink != 2)
        return fprintf(stderr, "hardlink metadata differs\n"), 1;
    if (readlink("symlink", symlink, sizeof(symlink)) != 8 || memcmp(symlink, "identity", 8))
        return fprintf(stderr, "symlink target differs\n"), 1;
    if (lgetxattr("identity", "user.marble.test", attr, sizeof(attr)) != 12 ||
        memcmp(attr, "marble-xattr", 12))
        return fprintf(stderr, "user xattr differs\n"), 1;
    unsigned char raw[64];
    if (lgetxattr("identity", "system.posix_acl_access", raw, sizeof(raw)) != sizeof(acl) ||
        memcmp(raw, acl, sizeof(acl)))
        return fprintf(stderr, "access ACL differs\n"), 1;
    if (lgetxattr("capillary", "security.capability", raw, sizeof(raw)) != sizeof(cap) ||
        memcmp(raw, cap, sizeof(cap)))
        return fprintf(stderr, "cap_net_raw+ep differs\n"), 1;
    puts("metadata=pass|uid=100000|gid=100001|symlink=identity|hardlink=same-inode|user.xattr=marble-xattr|acl.uid=100002|capability=cap_net_raw+ep");
    return 0;
}
