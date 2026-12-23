// SPDX-License-Identifier: MIT
// Emit only the .note.gnu.build-id metadata for driver files from known roots.
#include <elf.h>
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdint.h>
#include <sys/stat.h>
#include <sys/mman.h>
#include <string.h>
#include <unistd.h>

static int check(const unsigned char *p,size_t n,const char *name)
{
    Elf64_Ehdr eh;
    if(n<sizeof(eh)) return 1;
    memcpy(&eh,p,sizeof(eh));
    if(memcmp(eh.e_ident,ELFMAG,SELFMAG)||eh.e_ident[EI_CLASS]!=ELFCLASS64||
       eh.e_ident[EI_DATA]!=ELFDATA2LSB||eh.e_machine!=EM_AARCH64||eh.e_type!=ET_REL||
       eh.e_shentsize!=sizeof(Elf64_Shdr)||eh.e_shoff>n||
       eh.e_shnum>(n-eh.e_shoff)/sizeof(Elf64_Shdr)) return 1;
    for(unsigned i=0;i<eh.e_shnum;i++) {
        Elf64_Shdr s;
        memcpy(&s,p+eh.e_shoff+i*sizeof(s),sizeof s);
        if(s.sh_type!=SHT_NOTE||s.sh_offset>n||s.sh_size>n-s.sh_offset||s.sh_size!=36)continue;
        Elf64_Nhdr nh;
        memcpy(&nh,p+s.sh_offset,sizeof nh);
        if(nh.n_type!=NT_GNU_BUILD_ID||nh.n_namesz!=4||nh.n_descsz!=20||memcmp(p+s.sh_offset+sizeof nh,"GNU",4))continue;
        printf("note|%s|",name);
        for(unsigned j=0;j<s.sh_size;j++)printf("%02x",p[s.sh_offset+j]);
        putchar('\n');
        return 0;
    }
    return 2;
}
int main(int argc,char **argv)
{
    for(int i=1;i<argc;i++) {
        const char *path=argv[i];
        size_t len=strlen(path);
        if(len<5||strcmp(path+len-3,".ko")||strstr(path,"..")||path[0]!='/')return 1;
        int fd=open(path,O_RDONLY|O_CLOEXEC|O_NOFOLLOW);
        struct stat st;
        if(fd<0||fstat(fd,&st)||!S_ISREG(st.st_mode)||st.st_size<1||st.st_size>64*1024*1024)return 2;
        unsigned char *p=mmap(NULL,st.st_size,PROT_READ,MAP_PRIVATE,fd,0);
        if(p==MAP_FAILED)return 3;
        int rc=check(p,st.st_size,path);
        if(rc)printf("missing_note|%s|%d\n",path,rc);
        munmap(p,st.st_size);close(fd);
    }
    return 0;
}
