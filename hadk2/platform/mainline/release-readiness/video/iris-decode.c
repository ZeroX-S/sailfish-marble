#include <errno.h>
#include <fcntl.h>
#include <linux/videodev2.h>
#include <poll.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#define ARRAY_SIZE(a) (sizeof(a)/sizeof((a)[0]))
#define CHECK(e) do { if (!(e)) { fprintf(stderr, "%s:%d: %s failed, errno=%d (%s)\n", __func__, __LINE__, #e, errno, strerror(errno)); return 1; } } while (0)

static const enum v4l2_buf_type output = V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE;
static const enum v4l2_buf_type capture = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;

struct queue {
    enum v4l2_buf_type type;
    size_t count;
    struct { void *ptr; size_t length; } buffers[32];
};

static int init_buffer(struct v4l2_buffer *buffer, struct v4l2_plane *plane, enum v4l2_buf_type type, unsigned index)
{
    *plane = (struct v4l2_plane) {0};
    *buffer = (struct v4l2_buffer) {
        .type=type, .memory=V4L2_MEMORY_MMAP, .index=index, .length=1, .m.planes=plane,
    };
    return 0;
}

static int init_queue(int fd, struct queue *queue, size_t count)
{
    struct v4l2_requestbuffers req={.count=count,.type=queue->type,.memory=V4L2_MEMORY_MMAP};
    CHECK(ioctl(fd, VIDIOC_REQBUFS, &req)==0);
    CHECK(req.count>0 && req.count<=ARRAY_SIZE(queue->buffers));
    queue->count=req.count;
    for (unsigned i=0;i<req.count;i++) {
        struct v4l2_buffer buf;
        struct v4l2_plane plane;
        init_buffer(&buf,&plane,queue->type,i);
        CHECK(ioctl(fd, VIDIOC_QUERYBUF, &buf)==0);
        CHECK(buf.length==1);
        queue->buffers[i].length=plane.length;
        queue->buffers[i].ptr=mmap(NULL,plane.length,PROT_READ|PROT_WRITE,MAP_SHARED,fd,plane.m.mem_offset);
        CHECK(queue->buffers[i].ptr!=MAP_FAILED);
    }
    return 0;
}

static int submit(int fd, struct queue *queue, unsigned index, const uint8_t *data, size_t size, unsigned pts)
{
    CHECK(index<queue->count && size<=queue->buffers[index].length);
    struct v4l2_buffer buf;
    struct v4l2_plane plane;
    init_buffer(&buf,&plane,queue->type,index);
    if (data) memcpy(queue->buffers[index].ptr,data,size);
    plane.bytesused=size;
    plane.length=queue->buffers[index].length;
    buf.timestamp.tv_usec=pts*41666;
    CHECK(ioctl(fd, VIDIOC_QBUF,&buf)==0);
    return 0;
}

static int wait_resolution(int fd)
{
    for (int attempt=0;attempt<8;attempt++) {
        struct v4l2_event event={0};
        if (ioctl(fd, VIDIOC_DQEVENT,&event)==0) {
            if (event.type==V4L2_EVENT_SOURCE_CHANGE && (event.u.src_change.changes & V4L2_EVENT_SRC_CH_RESOLUTION))
                return 0;
            continue;
        }
        CHECK(errno==EAGAIN || errno==ENOENT);
        struct pollfd p={.fd=fd,.events=POLLPRI};
        CHECK(poll(&p,1,750)>=0);
    }
    fprintf(stderr,"no V4L2 source resolution event\n");
    return 1;
}

static unsigned luma_average(const uint8_t *image, unsigned stride, unsigned x, unsigned y)
{
    unsigned sum=0;
    for (unsigned row=y;row<y+10;row++) {
        for (unsigned col=x;col<x+10;col++) sum+=image[row*stride+col];
    }
    return sum/100;
}

int main(int argc, char **argv)
{
    if (argc!=4 || strcmp(argv[1],"/dev/video0")) return 2;
    const bool small=!strcmp(argv[3],"independent");
    CHECK(small || !strcmp(argv[3],"roundtrip"));
    int fd=open(argv[1],O_RDWR|O_NONBLOCK|O_CLOEXEC);
    CHECK(fd>=0);
    FILE *input=fopen(argv[2],"rb");
    CHECK(input);
    struct { uint8_t data[65536]; uint32_t size; } packet[8];
    for (unsigned i=0;i<ARRAY_SIZE(packet);i++) {
        CHECK(fread(&packet[i].size,4,1,input)==1 && packet[i].size && packet[i].size<=sizeof(packet[i].data));
        CHECK(fread(packet[i].data,1,packet[i].size,input)==packet[i].size);
    }
    CHECK(fgetc(input)==EOF && !ferror(input));
    fclose(input);
    struct v4l2_capability cap={0};
    CHECK(ioctl(fd,VIDIOC_QUERYCAP,&cap)==0);
    CHECK(strcmp((const char *)cap.driver,"iris_driver")==0);
    struct v4l2_event_subscription sub={.type=V4L2_EVENT_SOURCE_CHANGE};
    CHECK(ioctl(fd,VIDIOC_SUBSCRIBE_EVENT,&sub)==0);
    struct v4l2_format format={.type=output,.fmt.pix_mp={.pixelformat=V4L2_PIX_FMT_H264,.width=320,.height=240,.num_planes=1}};
    CHECK(ioctl(fd,VIDIOC_S_FMT,&format)==0 && format.fmt.pix_mp.pixelformat==V4L2_PIX_FMT_H264);
    struct queue out={.type=output}, in={.type=capture};
    CHECK(init_queue(fd,&out,8)==0);
    unsigned next=0;
    while (next<ARRAY_SIZE(packet) && next<out.count) {
        CHECK(submit(fd,&out,next,packet[next].data,packet[next].size,next)==0);
        next++;
    }
    CHECK(ioctl(fd,VIDIOC_STREAMON,&output)==0);
    CHECK(wait_resolution(fd)==0);
    format=(struct v4l2_format){.type=capture};
    CHECK(ioctl(fd,VIDIOC_G_FMT,&format)==0);
    printf("marble_iris_source_change|width=%u|height=%u\n",format.fmt.pix_mp.width,format.fmt.pix_mp.height);
    format.fmt.pix_mp.pixelformat=V4L2_PIX_FMT_NV12;
    CHECK(ioctl(fd,VIDIOC_S_FMT,&format)==0 && format.fmt.pix_mp.pixelformat==V4L2_PIX_FMT_NV12);
    unsigned stride=format.fmt.pix_mp.plane_fmt[0].bytesperline;
    CHECK(stride>=320 && stride<=4096 && format.fmt.pix_mp.height>=240 && format.fmt.pix_mp.num_planes==1);
    struct v4l2_selection selection={.type=capture,.target=V4L2_SEL_TGT_COMPOSE};
    CHECK(ioctl(fd,VIDIOC_G_SELECTION,&selection)==0);
    CHECK(selection.r.width==320 && selection.r.height==240 && selection.r.top==0 && selection.r.left==0);
    printf("marble_iris_visible_area|width=%u|height=%u\n",selection.r.width,selection.r.height);
    printf("marble_iris_capture_setup|format=NV12|stride=%u|allocated_height=%u\n",stride,format.fmt.pix_mp.height);
    CHECK(init_queue(fd,&in,16)==0);
    for (unsigned i=0;i<in.count;i++) CHECK(submit(fd,&in,i,NULL,0,0)==0);
    CHECK(ioctl(fd,VIDIOC_STREAMON,&capture)==0);
    unsigned frames=0, pattern[2]={0,0};
    bool drain=false;
    for (int attempt=0;attempt<30 && frames<ARRAY_SIZE(packet);attempt++) {
        struct v4l2_buffer b;
        struct v4l2_plane plane;
        init_buffer(&b,&plane,output,0);
        if (ioctl(fd,VIDIOC_DQBUF,&b)==0) {
            CHECK(!(b.flags & V4L2_BUF_FLAG_ERROR));
            if (next<ARRAY_SIZE(packet)) {
                CHECK(submit(fd,&out,b.index,packet[next].data,packet[next].size,next)==0);
                next++;
            }
        } else CHECK(errno==EAGAIN || errno==ENOENT);
        if (next==ARRAY_SIZE(packet) && !drain) {
            struct v4l2_decoder_cmd command={.cmd=V4L2_DEC_CMD_STOP};
            CHECK(ioctl(fd,VIDIOC_DECODER_CMD,&command)==0);
            drain=true;
        }
        init_buffer(&b,&plane,capture,0);
        if (ioctl(fd,VIDIOC_DQBUF,&b)==0) {
            CHECK(!(b.flags & V4L2_BUF_FLAG_ERROR) && b.index<in.count);
            if (plane.bytesused>plane.data_offset && plane.bytesused-plane.data_offset>stride*200) {
                CHECK(plane.bytesused<=in.buffers[b.index].length);
                const uint8_t *luma=(const uint8_t *)in.buffers[b.index].ptr+plane.data_offset;
                unsigned x=small?15:80, y=small?15:60;
                unsigned x2=small?55:240, y2=small?55:180;
                unsigned a=luma_average(luma,stride,x,y), c=luma_average(luma,stride,x2,y);
                unsigned d=luma_average(luma,stride,x,y2), e=luma_average(luma,stride,x2,y2);
                bool darkfirst=a<75 && c>165 && d>165 && e<75;
                bool brightfirst=a>165 && c<75 && d<75 && e>165;
                CHECK(b.sequence == frames);
                CHECK((frames & 1) ? brightfirst : darkfirst);
                pattern[brightfirst]++;
                printf("marble_iris_decoded_frame|sequence=%u|bytesused=%u|luma=%u,%u,%u,%u\n",b.sequence,plane.bytesused,a,c,d,e);
                frames++;
            }
            if (b.flags & V4L2_BUF_FLAG_LAST) break;
            CHECK(submit(fd,&in,b.index,NULL,0,0)==0);
        } else if (errno!=EAGAIN && errno!=EPIPE) {
            perror("VIDIOC_DQBUF capture");
            return 1;
        }
        struct pollfd p={.fd=fd,.events=POLLIN|POLLPRI};
        CHECK(poll(&p,1,150)>=0);
    }
    CHECK(frames==8 && pattern[0]==4 && pattern[1]==4);
    printf("marble_iris_decode=ready|input=H264|capture=NV12|frames=%u|checkerboard_phases=%u,%u\n",frames,pattern[0],pattern[1]);
    close(fd);
    return 0;
}
